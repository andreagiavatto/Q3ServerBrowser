//
//  GameViewModel.swift
//  Q3ServerBrowser
//
//  Created by Andrea G on 14/04/2022.
//

import SwiftUI
import Combine
import GameServerQueryLibrary

final class GameViewModel: ObservableObject {
    private var game: Game
    private var coordinator: Coordinator
    private var filterText: String?
    private var lastFetchedServers: [Server] = []
    private var refreshTask: Task<Void, Never>?
    private var currentSortOrder: [KeyPathComparator<Server>] = GameViewModel.defaultSortOrder

    /// Busiest servers first.
    static var defaultSortOrder: [KeyPathComparator<Server>] {
        [KeyPathComparator(\Server.currentPlayerCount, order: .reverse)]
    }

    // MARK: - Published state

    @MainActor @Published private(set) var currentMasterServer: MasterServer?
    @MainActor @Published var servers: [Server] = []
    @MainActor @Published private(set) var isUpdating: Bool = false
    @MainActor @Published var currentSelectedServer: Server.ID?

    // Filters, toggled from the toolbar filter menu. Changing any of them re-applies the filter.
    @MainActor @Published var hideEmpty: Bool = false { didSet { applyFilters() } }
    @MainActor @Published var hideFull: Bool = false { didSet { applyFilters() } }
    @MainActor @Published var hideLocked: Bool = false { didSet { applyFilters() } }
    @MainActor @Published var hideHighPing: Bool = false { didSet { applyFilters() } }

    @MainActor var hasActiveFilters: Bool {
        hideEmpty || hideFull || hideLocked || hideHighPing
    }

    /// Maps each MasterServer's `id` to the raw server count it returned.
    /// Updated as soon as `getServersList` responds; used by the Sidebar for count badges.
    @MainActor @Published private(set) var masterServerResults: [String: Int] = [:]

    /// Why the last refresh failed, for the list to show.
    @MainActor @Published private(set) var errorMessage: String?

    /// The time the most recent full refresh completed (both `isUpdating` transitions to `false`).
    @MainActor @Published private(set) var lastRefreshed: Date?

    var masterServers: [MasterServer] {
        game.masterServers
    }

    var currentGameType: SupportedGames {
        game.type
    }

    /// Number of servers fetched from the current master, before filtering.
    var totalServerCount: Int {
        lastFetchedServers.count
    }

    // MARK: - Init

    init(type: SupportedGames) {
        // Construct Game once and reuse it for the coordinator so we never
        // accidentally create two different coordinator instances.
        let newGame = Game(type: type)
        game = newGame
        coordinator = newGame.coordinator
    }

    // MARK: - Game switching

    @MainActor
    func switchGame(to type: SupportedGames) {
        // Both game and coordinator are updated from the same Game instance so
        // they are always in sync.
        let newGame = Game(type: type)
        game = newGame
        coordinator = newGame.coordinator
        refreshTask?.cancel()
        isUpdating = false
        errorMessage = nil
        servers = []
        lastFetchedServers = []
        currentMasterServer = nil
        currentSelectedServer = nil
        masterServerResults = [:]
        lastRefreshed = nil
    }

    // MARK: - Server lookup

    @MainActor
    func server(by id: Server.ID?) -> Server? {
        guard let id else { return nil }
        return servers.first { $0.id == id }
    }

    // MARK: - Master server refresh

    @MainActor
    func updateMasterServer(_ masterServer: MasterServer) async {
        currentMasterServer = masterServer
        await refreshCurrentList()
    }

    @MainActor
    func refreshCurrentList() async {
        guard let currentMasterServer = currentMasterServer else { return }
        // Only one refresh at a time: the previous one must not add to the new list.
        refreshTask?.cancel()
        servers = []
        lastFetchedServers = []
        currentSelectedServer = nil
        errorMessage = nil
        isUpdating = true
        let coordinator = self.coordinator
        let task = Task { await self.loadServers(from: currentMasterServer, using: coordinator) }
        refreshTask = task
        await task.value
    }

    // MARK: - Filtering and sorting

    @MainActor
    private func applyFilters() {
        filter(with: filterText)
    }

    @MainActor
    func sort(using comparators: [KeyPathComparator<Server>]) {
        currentSortOrder = comparators
        servers.sort(using: comparators)
    }

    @MainActor
    func filter(with text: String?) {
        guard let text = text, !text.isEmpty else {
            filterText = nil
            servers = lastFetchedServers.filter { satisfiesAllCurrentFilterCriteria(server: $0) }
            if !currentSortOrder.isEmpty { servers.sort(using: currentSortOrder) }
            return
        }
        filterText = text
        servers = lastFetchedServers.filter { satisfiesAllCurrentFilterCriteria(server: $0) }
        if !currentSortOrder.isEmpty { servers.sort(using: currentSortOrder) }
    }

    // MARK: - Server status update

    @MainActor
    func updateServerStatus(_ server: Server) async {
        do {
            // Server is a value type — capture the returned updated copy and
            // write it back into both the visible list and the backing store so
            // that ping, players, and rules are actually persisted.
            let updated = try await coordinator.updateServerStatus(server)
            if let idx = servers.firstIndex(where: { $0.id == updated.id }) {
                servers[idx] = updated
            }
            if let idx = lastFetchedServers.firstIndex(where: { $0.id == updated.id }) {
                lastFetchedServers[idx] = updated
            }
        } catch {
            NLog.error(error)
        }
    }

    // MARK: - Private

    @MainActor
    private func loadServers(from masterServer: MasterServer, using coordinator: Coordinator) async {
        do {
            let rawServers = try await coordinator.getServersList(
                ip: masterServer.hostname, port: masterServer.port)
            try Task.checkCancellation()

            // Record how many addresses the master returned immediately so the
            // sidebar badge appears before individual servers are queried.
            masterServerResults[masterServer.id] = rawServers.count

            // Filtering and sorting the whole list for every server is slow, so
            // the visible list is updated at most four times a second.
            var lastShown = Date.distantPast
            for try await server in await coordinator.fetchServersInfo(for: rawServers) {
                try Task.checkCancellation()
                lastFetchedServers.append(server)
                if Date().timeIntervalSince(lastShown) > 0.25 {
                    applyFilters()
                    lastShown = Date()
                }
            }
            try Task.checkCancellation()
            applyFilters()
            isUpdating = false
            lastRefreshed = Date()
        } catch {
            // A cancelled refresh was replaced by another one, which owns the state now.
            guard !Task.isCancelled else { return }
            NLog.error(error)
            applyFilters()
            errorMessage = "\(masterServer.hostname) didn’t answer. Check your connection or try another master server."
            isUpdating = false
        }
    }

    @MainActor
    private func satisfiesAllCurrentFilterCriteria(server: Server) -> Bool {
        if hideFull, server.isFullServer { return false }
        if hideEmpty, server.isEmptyServer || server.humanPlayers == 0 { return false }
        if hideLocked, server.isPasswordProtected { return false }
        if hideHighPing, server.pingInt >= PingThreshold.critical { return false }
        return isIncludedInFilter(server: server)
    }

    private func isIncludedInFilter(server: Server) -> Bool {
        guard let text = filterText else { return true }
        return server.displayName.localizedCaseInsensitiveContains(text)
            || server.map.localizedCaseInsensitiveContains(text)
            || server.mod.localizedCaseInsensitiveContains(text)
            || server.gametype.localizedCaseInsensitiveContains(text)
            || server.hostname.localizedCaseInsensitiveContains(text)
            || server.players.contains { $0.name.localizedCaseInsensitiveContains(text) }
    }
}
