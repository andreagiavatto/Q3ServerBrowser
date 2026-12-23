//
//  ServerCatalog.swift
//  Q3ServerBrowser
//

import Foundation
import GameServerQueryLibrary

/// The servers known for one sidebar entry. A refresh updates them in place:
/// nothing is removed until it ends, so the list never empties under the user.
/// Queries get lost, so a server leaves only after missing two refreshes in a row.
struct ServerCatalog {
    private(set) var servers: [Server.ID: Server] = [:]
    /// Servers kept in the list although they stopped answering.
    private(set) var silent: Set<Server.ID> = []
    /// Servers that didn't answer the last refresh, but did answer the one before.
    private var missed: Set<Server.ID> = []
    private var answered: Set<Server.ID> = []

    var isEmpty: Bool { servers.isEmpty }

    /// The servers where someone is known to be playing.
    var occupied: [Server] {
        servers.values.filter { !silent.contains($0.id) && !$0.isEmptyServer && !$0.isUnconfirmed }
    }

    var peopleCount: Int { occupied.reduce(0) { $0 + $1.peopleCount } }

    mutating func beginRefresh() {
        answered = []
    }

    mutating func receive(_ server: Server) {
        var server = server
        if let earlier = servers[server.id] { server.keepDetails(of: earlier) }
        servers[server.id] = server
        silent.remove(server.id)
        missed.remove(server.id)
        answered.insert(server.id)
    }

    /// Drops the servers that missed this refresh and the one before, except those
    /// in `keeping`, which stay marked as silent.
    mutating func finishRefresh(keeping: [Server]) {
        let absent = Set(servers.keys).subtracting(answered)
        let missedOnce = absent.subtracting(missed).subtracting(silent)
        for id in absent.subtracting(missedOnce) where !keeping.contains(where: { $0.id == id }) {
            servers[id] = nil
        }
        for server in keeping where servers[server.id] == nil { servers[server.id] = server }
        silent = Set(servers.keys).subtracting(answered).subtracting(missedOnce)
        missed = missedOnce
    }

    /// Stores newer details for a server already in the list.
    mutating func update(_ server: Server) {
        guard servers[server.id] != nil else { return }
        receive(server)
    }

    mutating func remove(_ id: Server.ID) {
        servers[id] = nil
        silent.remove(id)
        missed.remove(id)
    }
}
