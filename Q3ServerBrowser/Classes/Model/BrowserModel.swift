//
//  BrowserModel.swift
//  Q3ServerBrowser
//

import Foundation
import Combine
import GameServerQueryLibrary

/// An entry in the sidebar.
enum BrowserSection: Hashable {
    case game(SupportedGames)
    case favourites

    static let all: [BrowserSection] = SupportedGames.allCases.map { .game($0) } + [.favourites]

    var title: String {
        switch self {
        case .game(let game): return game.name
        case .favourites: return "Favourites"
        }
    }

    var storageKey: String {
        switch self {
        case .game(let game): return game.storageKey
        case .favourites: return "favourites"
        }
    }
}

/// Holds answers until the list is ready to show them.
private actor CheckInbox {
    private var checks: [ServerCheck] = []
    private var isFinished = false

    func add(_ check: ServerCheck) { checks.append(check) }
    func finish() { isFinished = true }

    /// The answers since the last call, and whether more can follow.
    func take() -> (checks: [ServerCheck], isLast: Bool) {
        defer { checks = [] }
        return (checks, isFinished)
    }
}

/// Holds each section's servers, refreshes them, and derives the visible list.
@MainActor
final class BrowserModel: ObservableObject {
    struct Progress: Equatable {
        var checked = 0
        var total = 0
    }

    struct SectionState {
        var catalog = ServerCatalog()
        /// Set while a refresh runs. The total is 0 until the master servers answer.
        var progress: Progress?
        var lastRefreshed: Date?
        /// No master server answered the last refresh.
        var didFail = false
        var heldOrder: [Server.ID: Int]?
        var mode: String?
        var showsEmpty = false
    }

    let preferences: Preferences

    @Published private(set) var section: BrowserSection
    @Published private(set) var states: [BrowserSection: SectionState] = [:]
    @Published private(set) var listing = ServerListing()
    /// Master servers that didn't answer when last asked.
    @Published private(set) var silentMasters: Set<MasterServer.ID> = []

    @Published var selection: Server.ID? {
        didSet {
            guard selection != oldValue else { return }
            rebuild()
            refreshSelectedServer()
        }
    }
    @Published var search = "" { didSet { rebuild() } }
    @Published var sortOrder = ServerRow.busiestFirst { didSet { applySortOrder() } }

    private let coordinators: [SupportedGames: any Coordinator]
    private var refreshes: [BrowserSection: Task<Void, Never>] = [:]
    private var selectionRefresh: Task<Void, Never>?

    init(preferences: Preferences, coordinators: [SupportedGames: any Coordinator]? = nil) {
        self.preferences = preferences
        // With 32 or more queries at once, a refresh soon after another one lost
        // about half its answers. With 16 it lost none.
        self.coordinators = coordinators ?? Dictionary(uniqueKeysWithValues: SupportedGames.allCases.map {
            ($0, Q3Coordinator(game: $0, maxConcurrentQueries: 16))
        })
        section = BrowserSection.all.first { $0.storageKey == preferences.lastSection } ?? .game(.quake3)
        preferences.onChange = { [weak self] in self?.rebuild() }
    }

    // MARK: - Current section

    var state: SectionState { states[section] ?? SectionState() }

    var filter: ServerFilter {
        ServerFilter(mode: state.mode,
                     hasRoom: preferences.hasRoom,
                     lowPing: preferences.lowPing,
                     noPassword: preferences.noPassword,
                     search: search)
    }

    var selectedRow: ServerRow? {
        guard let selection else { return nil }
        return listing.rows.first { $0.id == selection }
    }

    /// Shown beside a sidebar entry: people playing, or the number of favourites.
    func badge(for section: BrowserSection) -> Int {
        guard section != .favourites else { return preferences.favourites.count }
        return states[section]?.catalog.peopleCount ?? 0
    }

    func select(_ newSection: BrowserSection) {
        guard newSection != section else { return }
        section = newSection
        preferences.lastSection = newSection.storageKey
        selection = nil
        search = ""
        rebuild()
        refreshIfNeeded()
    }

    func setMode(_ mode: String?) {
        states[section, default: SectionState()].mode = mode
        rebuild()
    }

    func toggleEmptyServers() {
        states[section, default: SectionState()].showsEmpty.toggle()
        rebuild()
    }

    func clearFilters() {
        states[section, default: SectionState()].mode = nil
        preferences.hasRoom = false
        preferences.lowPing = false
        preferences.noPassword = false
        search = ""
    }

    // MARK: - Favourites

    func isFavourite(_ id: Server.ID) -> Bool {
        preferences.favourites.contains { $0.id == id }
    }

    func toggleFavourite(_ row: ServerRow) {
        if isFavourite(row.id) {
            preferences.favourites.removeAll { $0.id == row.id }
            states[.favourites]?.catalog.remove(row.id)
        } else if case .game(let game) = section {
            preferences.favourites.append(
                Favourite(game: game.storageKey, address: row.id, name: row.rawName))
            if !row.isSilent, states[.favourites] != nil {
                states[.favourites]?.catalog.receive(row.server)
            }
        }
        rebuild()
    }

    private func favourites(of game: SupportedGames) -> [Server] {
        preferences.favourites.filter { $0.game == game.storageKey }.compactMap(\.server)
    }

    /// Keeps the saved names current, so an unreachable favourite is still recognisable.
    private func updateFavouriteNames(from catalog: ServerCatalog) {
        var favourites = preferences.favourites
        for index in favourites.indices {
            if let name = catalog.servers[favourites[index].id]?.originalName, !name.isEmpty {
                favourites[index].name = name
            }
        }
        if favourites != preferences.favourites { preferences.favourites = favourites }
    }

    // MARK: - Refreshing

    /// Loads the section the first time it is shown.
    func refreshIfNeeded() {
        let state = self.state
        if state.progress == nil, state.lastRefreshed == nil { refresh() }
    }

    func refresh() {
        let section = self.section
        refreshes[section]?.cancel()
        states[section, default: SectionState()].didFail = false
        states[section]?.progress = Progress()
        states[section]?.catalog.beginRefresh()
        // On a first load there is no order to keep, so servers are sorted as they answer.
        let hasRows = !(states[section]?.catalog.isEmpty ?? true)
        states[section]?.heldOrder = hasRows ? currentOrder() : nil
        rebuild()
        refreshes[section] = Task { await load(section) }
    }

    /// Waits for the current section's refresh. Used by tests.
    func waitForRefresh() async {
        await refreshes[section]?.value
    }

    private func load(_ section: BrowserSection) async {
        switch section {
        case .game(let game):
            let masters = preferences.enabledMasters(for: game)
            let (listed, failed) = await askMasters(masters, game: game)
            guard !Task.isCancelled else { return }
            silentMasters.subtract(masters.map(\.id))
            silentMasters.formUnion(failed)

            guard failed.count < masters.count else {
                states[section]?.progress = nil
                states[section]?.heldOrder = nil
                states[section]?.didFail = true
                rebuild()
                return
            }

            // Listed servers are asked too, even when no master server that
            // answered knows them.
            let previous = states[section]?.catalog.servers.values.map { Server(ip: $0.ip, port: $0.port) } ?? []
            let known = preferences.knownAddresses(for: game)
            let favourites = favourites(of: game)
            let candidates = checkOrder(favourites: favourites, others: listed + previous, known: known)
            // Most addresses never answer, so only likely ones get a second attempt.
            let retrying = known.isEmpty ? nil : known.union(favourites.map(\.id))
            guard await check([(game, candidates)], retrying: retrying, in: section) else { return }
            if let catalog = states[section]?.catalog {
                preferences.setKnownAddresses(
                    Set(catalog.servers.keys).subtracting(catalog.silent), for: game)
            }

        case .favourites:
            let groups = SupportedGames.allCases.map { ($0, favourites(of: $0)) }
            _ = await check(groups, retrying: nil, in: section)
        }
    }

    /// Every address the master servers list, each once, and the ones that didn't answer.
    private func askMasters(_ masters: [MasterServer],
                            game: SupportedGames) async -> (servers: [Server], failed: Set<MasterServer.ID>) {
        guard let coordinator = coordinators[game] else { return ([], Set(masters.map(\.id))) }
        return await withTaskGroup(of: (MasterServer.ID, [Server]?).self) { group in
            for master in masters {
                group.addTask {
                    (master.id, try? await coordinator.getServersList(ip: master.hostname, port: master.port))
                }
            }
            var servers: [Server] = []
            var failed: Set<MasterServer.ID> = []
            for await (id, list) in group {
                if let list { servers += list } else { failed.insert(id) }
            }
            return (servers, failed)
        }
    }

    private func checkOrder(favourites: [Server], others: [Server], known: Set<Server.ID>) -> [Server] {
        let all = favourites
            + others.filter { known.contains($0.id) }
            + others.filter { !known.contains($0.id) }
        var seen: Set<Server.ID> = []
        return all.filter { seen.insert($0.id).inserted }
    }

    /// Queries the servers and updates the section. Returns false if it was cancelled.
    private func check(_ groups: [(SupportedGames, [Server])],
                       retrying: Set<Server.ID>?,
                       in section: BrowserSection) async -> Bool {
        states[section]?.progress = Progress(checked: 0, total: groups.reduce(0) { $0 + $1.1.count })
        var checked = 0

        for (game, servers) in groups where !servers.isEmpty {
            guard let coordinator = coordinators[game] else { continue }
            // Drawing the list is slow, so answers are gathered off the main actor
            // and shown together, at most four times a second.
            let inbox = CheckInbox()
            let checks = await coordinator.checkServers(servers, retrying: retrying)
            let collecting = Task.detached {
                for await check in checks { await inbox.add(check) }
                await inbox.finish()
            }
            var isLast = false
            while !isLast {
                try? await Task.sleep(for: .milliseconds(250))
                let batch = await inbox.take()
                guard !Task.isCancelled else {
                    collecting.cancel()
                    return false
                }
                isLast = batch.isLast
                checked += batch.checks.count
                show(batch.checks.compactMap(\.server), checked: checked, in: section)
            }
        }
        guard !Task.isCancelled else { return false }

        var keeping: [Server]
        switch section {
        case .game(let game): keeping = favourites(of: game)
        case .favourites: keeping = SupportedGames.allCases.flatMap { favourites(of: $0) }
        }
        if section == self.section, let selected = selection.flatMap({ states[section]?.catalog.servers[$0] }) {
            keeping.append(selected)
        }
        states[section]?.catalog.finishRefresh(keeping: keeping)
        states[section]?.progress = nil
        states[section]?.heldOrder = nil
        states[section]?.lastRefreshed = Date()
        if let catalog = states[section]?.catalog { updateFavouriteNames(from: catalog) }
        rebuild()
        return true
    }

    private func show(_ servers: [Server], checked: Int, in section: BrowserSection) {
        states[section]?.progress?.checked = checked
        for server in servers { states[section]?.catalog.receive(server) }
        if section == self.section { rebuild() }
    }

    /// Gets the selected server's current details without waiting for a refresh.
    private func refreshSelectedServer() {
        selectionRefresh?.cancel()
        guard let selection,
              let server = states[section]?.catalog.servers[selection],
              let coordinator = game(of: selection).flatMap({ coordinators[$0] })
        else { return }
        selectionRefresh = Task {
            guard let info = try? await coordinator.updateServerInfo(server),
                  let updated = try? await coordinator.updateServerStatus(info),
                  !Task.isCancelled
            else { return }
            for key in states.keys { states[key]?.catalog.update(updated) }
            rebuild()
        }
    }

    private func game(of id: Server.ID) -> SupportedGames? {
        if case .game(let game) = section { return game }
        let key = preferences.favourites.first { $0.id == id }?.game
        return SupportedGames.allCases.first { $0.storageKey == key }
    }

    // MARK: - Visible list

    private func currentOrder() -> [Server.ID: Int] {
        Dictionary(uniqueKeysWithValues: listing.rows.enumerated().map { ($1.id, $0) })
    }

    /// Choosing a column re-sorts at once, even during a refresh, and the new
    /// order is then kept until the refresh ends.
    private func applySortOrder() {
        let wasHeld = states[section]?.heldOrder != nil
        states[section]?.heldOrder = nil
        rebuild()
        if wasHeld { states[section]?.heldOrder = currentOrder() }
    }

    private func rebuild() {
        let state = self.state
        let favourites = Dictionary(preferences.favourites.map { ($0.id, $0) }) { first, _ in first }
        var gameNames: [Server.ID: String] = [:]
        if section == .favourites {
            let names = Dictionary(uniqueKeysWithValues: SupportedGames.allCases.map { ($0.storageKey, $0.name) })
            gameNames = favourites.compactMapValues { names[$0.game] }
        }
        let options = ServerListing.Options(filter: filter,
                                            showsEmpty: state.showsEmpty || section == .favourites,
                                            order: sortOrder,
                                            heldOrder: state.heldOrder,
                                            selection: selection)
        let updated = ServerListing(catalog: state.catalog,
                                    favourites: favourites,
                                    gameNames: gameNames,
                                    options: options)
        if updated != listing { listing = updated }
    }
}
