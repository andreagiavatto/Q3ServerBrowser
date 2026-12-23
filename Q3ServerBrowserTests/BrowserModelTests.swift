//
//  BrowserModelTests.swift
//  Q3ServerBrowserTests
//

import Combine
import Foundation
import Testing
import GameServerQueryLibrary
@testable import Q3ServerBrowser

/// Answers from memory instead of the network.
actor FakeCoordinator: Coordinator {
    /// What each master server lists. A missing one doesn't answer.
    var masters: [String: [Server]]
    /// The servers that answer.
    var online: [Server.ID: Server]
    private(set) var checkedOrder: [Server.ID] = []
    private(set) var retried: Set<Server.ID>?

    init(masters: [String: [Server]], online: [Server]) {
        self.masters = masters
        self.online = Dictionary(uniqueKeysWithValues: online.map { ($0.id, $0) })
    }

    func set(masters: [String: [Server]], online: [Server]) {
        self.masters = masters
        self.online = Dictionary(uniqueKeysWithValues: online.map { ($0.id, $0) })
    }

    func getServersList(ip: String, port: String) async throws -> [Server] {
        guard let list = masters[ip] else { throw URLError(.timedOut) }
        return list.map { Server(ip: $0.ip, port: $0.port) }
    }

    func checkServers(_ servers: [Server], retrying: Set<Server.ID>?) -> AsyncStream<ServerCheck> {
        retried = retrying
        checkedOrder = servers.map(\.id)
        let checks = servers.map { ServerCheck(id: $0.id, server: online[$0.id]) }
        return AsyncStream { continuation in
            checks.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }

    func fetchServersInfo(for servers: [Server]) -> AsyncThrowingStream<Server, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func updateServerInfo(_ server: Server) async throws -> Server {
        guard let server = online[server.id] else { throw URLError(.timedOut) }
        return server
    }

    func updateServerStatus(_ server: Server) async throws -> Server { server }
}

@MainActor
@Suite("Browser")
struct BrowserModelTests {
    private let first = "master.ioquake3.org"
    private let second = "dpmaster.deathmask.net"
    private let one = makeServer(1, name: "^1One", players: 5)
    private let two = makeServer(2, players: 3)
    private let three = makeServer(3, players: 1)

    private func makePreferences(_ name: String = UUID().uuidString) -> Preferences {
        Preferences(defaults: UserDefaults(suiteName: name)!)
    }

    private func makeModel(_ quake3: FakeCoordinator, preferences: Preferences? = nil) -> BrowserModel {
        BrowserModel(preferences: preferences ?? makePreferences(),
                     coordinators: [.quake3: quake3, .urbanTerror: FakeCoordinator(masters: [:], online: [])])
    }

    private func refresh(_ model: BrowserModel) async {
        model.refresh()
        await model.waitForRefresh()
    }

    @Test("Lists from several master servers are merged, each server once")
    func mergesMasters() async {
        let coordinator = FakeCoordinator(masters: [first: [one, two], second: [two, three]], online: [one, two, three])
        let model = makeModel(coordinator)
        await refresh(model)
        #expect(model.listing.rows.map(\.id) == [one.id, two.id, three.id])
        #expect(await coordinator.checkedOrder.count == 3)
        #expect(model.state.progress == nil)
        #expect(model.state.lastRefreshed != nil)
        #expect(model.silentMasters.count == 5)
    }

    @Test("When no master server answers, the old list stays")
    func allMastersFail() async {
        let coordinator = FakeCoordinator(masters: [first: [one]], online: [one])
        let model = makeModel(coordinator)
        await refresh(model)
        await coordinator.set(masters: [:], online: [])
        await refresh(model)
        #expect(model.state.didFail)
        #expect(model.listing.rows.map(\.id) == [one.id])
    }

    @Test("A master server going down doesn't remove servers that still answer")
    func oneMasterFails() async {
        let coordinator = FakeCoordinator(masters: [first: [one], second: [two]], online: [one, two])
        let model = makeModel(coordinator)
        await refresh(model)
        await coordinator.set(masters: [first: [one]], online: [one, two])
        await refresh(model)
        #expect(model.listing.rows.map(\.id) == [one.id, two.id])
    }

    @Test("The selection survives a refresh, even when the server goes silent")
    func keepsSelection() async {
        let coordinator = FakeCoordinator(masters: [first: [one, two]], online: [one, two])
        let model = makeModel(coordinator)
        await refresh(model)
        model.selection = two.id
        await coordinator.set(masters: [first: [one]], online: [one])
        await refresh(model)
        #expect(model.selectedRow?.isSilent == false)
        await refresh(model)
        #expect(model.selectedRow?.isSilent == true)
    }

    @Test("Refreshes without any master server don't count as missed")
    func failedRefreshesAreNotMisses() async {
        let coordinator = FakeCoordinator(masters: [first: [one, two]], online: [one, two])
        let model = makeModel(coordinator)
        await refresh(model)
        await coordinator.set(masters: [:], online: [])
        await refresh(model)
        await refresh(model)
        await coordinator.set(masters: [first: [one]], online: [one])
        await refresh(model)
        #expect(model.listing.rows.map(\.id) == [one.id, two.id])
        await refresh(model)
        #expect(model.listing.rows.map(\.id) == [one.id])
    }

    @Test("A listed server is asked again even when no master server lists it any more")
    func delistedServer() async {
        let coordinator = FakeCoordinator(masters: [first: [one, two]], online: [one, two])
        let model = makeModel(coordinator)
        await refresh(model)
        await coordinator.set(masters: [first: [one]], online: [one, two])
        await refresh(model)
        #expect(await Set(coordinator.checkedOrder) == [one.id, two.id])
    }

    @Test("Only known servers and favourites get a second attempt, once some are known")
    func retries() async {
        let preferences = makePreferences()
        preferences.favourites = [Favourite(game: "quake3", address: three.id, name: "Three")]
        let coordinator = FakeCoordinator(masters: [first: [one, two]], online: [one])
        let model = makeModel(coordinator, preferences: preferences)
        await refresh(model)
        #expect(await coordinator.retried == nil)
        await refresh(model)
        #expect(await coordinator.retried == [one.id, three.id])
    }

    @Test("The sidebar doesn't count players of a server without details")
    func badgeIgnoresUnconfirmed() async {
        let fake = makeServer(4, players: 52, max: 64, rules: [])
        let model = makeModel(FakeCoordinator(masters: [first: [one, fake]], online: [one, fake]))
        await refresh(model)
        #expect(model.badge(for: .game(.quake3)) == 5)
        #expect(model.listing.rows.map(\.id) == [one.id, fake.id])
    }

    @Test("Favourites first, then servers that answered before")
    func checkOrder() async {
        let preferences = makePreferences()
        preferences.setKnownAddresses([two.id], for: .quake3)
        preferences.favourites = [Favourite(game: "quake3", address: three.id, name: "Three")]
        let coordinator = FakeCoordinator(masters: [first: [one, two]], online: [one, two, three])
        await refresh(makeModel(coordinator, preferences: preferences))
        #expect(await coordinator.checkedOrder == [three.id, two.id, one.id])
        #expect(preferences.knownAddresses(for: .quake3) == [one.id, two.id, three.id])
    }

    @Test("Favourites work without a master server and keep the last known name")
    func favourites() async {
        let preferences = makePreferences()
        preferences.favourites = [Favourite(game: "quake3", address: one.id, name: "old name"),
                                  Favourite(game: "quake3", address: two.id, name: "^2Gone")]
        let model = makeModel(FakeCoordinator(masters: [:], online: [one]), preferences: preferences)
        model.select(.favourites)
        await model.waitForRefresh()
        #expect(model.listing.rows.map(\.rawName) == ["^1One", "^2Gone"])
        #expect(model.listing.rows.map(\.isSilent) == [false, true])
        #expect(model.listing.rows.first?.gameName == "Quake 3 Arena")
        #expect(preferences.favourites.map(\.name) == ["^1One", "^2Gone"])
    }

    @Test("Starring adds and removes a favourite")
    func toggleFavourite() async throws {
        let model = makeModel(FakeCoordinator(masters: [first: [one]], online: [one]))
        await refresh(model)
        model.toggleFavourite(try #require(model.listing.rows.first))
        #expect(model.listing.rows.first?.isFavourite == true)
        #expect(model.badge(for: .favourites) == 1)
        model.toggleFavourite(try #require(model.listing.rows.first))
        #expect(model.preferences.favourites.isEmpty)
    }

    @Test("Switching game keeps each list")
    func switchingGames() async {
        let model = makeModel(FakeCoordinator(masters: [first: [one]], online: [one]))
        await refresh(model)
        model.select(.game(.urbanTerror))
        #expect(model.listing.rows.isEmpty)
        model.select(.game(.quake3))
        #expect(model.listing.rows.map(\.id) == [one.id])
        #expect(model.badge(for: .game(.quake3)) == 5)
    }

    @Test("Answers that arrive during a slow redraw are shown together")
    func slowRedraws() async {
        let servers = (1...40).map { makeServer($0, players: 1) }
        let model = makeModel(FakeCoordinator(masters: [first: servers], online: servers))
        var redraws = 0
        let drawing = model.$listing.dropFirst().sink { _ in
            redraws += 1
            // Drawing happens after the change is published, on the main thread.
            DispatchQueue.main.async { Thread.sleep(forTimeInterval: 0.3) }
        }
        await refresh(model)
        drawing.cancel()
        #expect(model.listing.rows.count == 40)
        #expect(redraws <= 4)
    }

    @Test("Clearing filters brings everything back")
    func clearFilters() async {
        let model = makeModel(FakeCoordinator(masters: [first: [one]], online: [one]))
        await refresh(model)
        model.setMode("CTF")
        model.preferences.lowPing = true
        model.search = "nothing like this"
        #expect(model.listing.rows.isEmpty)
        model.clearFilters()
        #expect(model.listing.rows.count == 1)
        #expect(!model.filter.isActive)
    }
}

@MainActor
@Suite("Preferences")
struct PreferencesTests {
    @Test("Choices are kept between launches")
    func persistence() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let before = Preferences(defaults: defaults)
        let master = Game(type: .quake3).masterServers[0]
        before.favourites = [Favourite(game: "quake3", address: "1.2.3.4:27960", name: "^1A")]
        before.lastSection = "urbanTerror"
        before.noPassword = true
        before.colouredNames = false
        before.setEnabled(false, master, for: .quake3)

        let after = Preferences(defaults: defaults)
        #expect(after.favourites == before.favourites)
        #expect(after.noPassword && !after.hasRoom && !after.colouredNames)
        #expect(!after.isEnabled(master, for: .quake3))
        #expect(BrowserModel(preferences: after, coordinators: [:]).section == .game(.urbanTerror))
    }

    @Test("A game's last master server can't be turned off")
    func lastMaster() throws {
        let preferences = Preferences(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        for master in Game(type: .urbanTerror).masterServers { preferences.setEnabled(false, master, for: .urbanTerror) }
        #expect(preferences.enabledMasters(for: .urbanTerror).count == 1)
    }

    @Test("A damaged favourite is skipped", arguments: ["", "1.2.3.4", "1.2.3.4:port", "1.2.3.4:99999"])
    func damagedFavourite(address: String) {
        #expect(Favourite(game: "quake3", address: address, name: "x").server == nil)
    }
}
