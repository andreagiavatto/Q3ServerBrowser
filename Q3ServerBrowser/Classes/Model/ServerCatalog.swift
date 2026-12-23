//
//  ServerCatalog.swift
//  Q3ServerBrowser
//

import Foundation
import GameServerQueryLibrary

/// The servers known for one sidebar entry. A refresh updates them in place:
/// nothing is removed until it ends, so the list never empties under the user.
struct ServerCatalog {
    private(set) var servers: [Server.ID: Server] = [:]
    /// Servers kept in the list although they didn't answer the last refresh.
    private(set) var silent: Set<Server.ID> = []
    private var answered: Set<Server.ID> = []

    var isEmpty: Bool { servers.isEmpty }

    mutating func beginRefresh() {
        answered = []
    }

    mutating func receive(_ server: Server) {
        servers[server.id] = server
        silent.remove(server.id)
        answered.insert(server.id)
    }

    /// Drops the servers that didn't answer, except those in `keeping`, which
    /// stay marked as silent.
    mutating func finishRefresh(keeping: [Server]) {
        var kept: [Server.ID: Server] = [:]
        for server in keeping where !answered.contains(server.id) {
            kept[server.id] = servers[server.id] ?? server
        }
        silent = Set(kept.keys)
        servers = servers.filter { answered.contains($0.key) }
        servers.merge(kept) { current, _ in current }
    }

    /// Stores newer details for a server already in the list.
    mutating func update(_ server: Server) {
        guard servers[server.id] != nil else { return }
        servers[server.id] = server
        silent.remove(server.id)
        answered.insert(server.id)
    }

    mutating func remove(_ id: Server.ID) {
        servers[id] = nil
        silent.remove(id)
    }
}
