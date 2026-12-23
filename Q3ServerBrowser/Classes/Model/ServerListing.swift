//
//  ServerListing.swift
//  Q3ServerBrowser
//

import Foundation
import GameServerQueryLibrary

/// What the user narrows the list with. All parts apply together.
struct ServerFilter: Equatable {
    /// A mode label such as "CTF", or `nil` for all modes.
    var mode: String?
    var hasRoom = false
    var lowPing = false
    var noPassword = false
    var search = ""

    var trimmedSearch: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isActive: Bool {
        mode != nil || hasRoom || lowPing || noPassword || !trimmedSearch.isEmpty
    }

    fileprivate func allows(_ server: Server) -> Bool {
        if let mode, server.modeLabel != mode { return false }
        if hasRoom, server.isFullServer { return false }
        if lowPing, !(1..<PingThreshold.warning).contains(server.pingInt) { return false }
        if noPassword, server.isPasswordProtected { return false }
        return true
    }
}

/// One line of the server list.
struct ServerRow: Identifiable, Equatable {
    let server: Server
    /// The name to show, with its colour codes.
    let rawName: String
    let isFavourite: Bool
    let isSilent: Bool
    /// Claims players but never sent its details.
    let isUnconfirmed: Bool
    /// The player the search found here.
    let matchedPlayer: String?
    /// Set when another server in the list has the same name.
    let address: String?
    /// Set in Favourites, which mixes games.
    let gameName: String?

    var id: Server.ID { server.id }

    // Values the columns sort by.
    let nameKey: String
    var mode: String { server.modeLabel }
    var map: String { server.map }
    var players: Int { isSilent ? -1 : server.currentPlayerCount }
    /// Unknown pings sort after every real one.
    var ping: Int { server.pingInt > 0 && !isSilent ? server.pingInt : .max }

    static let busiestFirst = [
        KeyPathComparator(\ServerRow.players, order: .reverse),
        KeyPathComparator(\ServerRow.nameKey)
    ]
}

/// The list as shown: filtered, sorted, with empty servers folded away.
struct ServerListing: Equatable {
    var rows: [ServerRow] = []
    /// Empty servers that pass the filters. They are in `rows` only when asked for.
    var emptyCount = 0
    /// Modes to offer as filters.
    var modes: [String] = []
    var peopleCount = 0
    var occupiedCount = 0

    struct Options {
        var filter = ServerFilter()
        var showsEmpty = false
        var order = ServerRow.busiestFirst
        /// Positions to keep while a refresh runs, so rows don't move under the pointer.
        var heldOrder: [Server.ID: Int]?
        var selection: Server.ID?
    }

    init() {}

    init(catalog: ServerCatalog,
         favourites: [Server.ID: Favourite],
         gameNames: [Server.ID: String] = [:],
         options: Options) {
        let filter = options.filter
        let search = filter.trimmedSearch
        let all = Array(catalog.servers.values)

        func rawName(_ server: Server) -> String {
            if !server.originalName.isEmpty { return server.originalName }
            return favourites[server.id]?.name ?? server.hostname
        }

        var nameCounts: [String: Int] = [:]
        for server in all { nameCounts[rawName(server).q3Cleaned, default: 0] += 1 }

        var visible: [ServerRow] = []
        for server in all where filter.allows(server) {
            let raw = rawName(server)
            let name = raw.q3Cleaned
            let isSilent = catalog.silent.contains(server.id)
            var matchedPlayer: String?
            if !search.isEmpty {
                matchedPlayer = isSilent ? nil : server.players.first {
                    $0.name.localizedCaseInsensitiveContains(search)
                }?.originalName
                let texts = [name, server.hostname, server.map, server.mod, server.modeLabel]
                guard matchedPlayer != nil
                        || texts.contains(where: { $0.localizedCaseInsensitiveContains(search) })
                else { continue }
            }
            // Empty servers fold away, but not while a refresh holds their place.
            if server.isEmptyServer, !isSilent {
                emptyCount += 1
                if search.isEmpty, !options.showsEmpty, server.id != options.selection,
                   options.heldOrder?[server.id] == nil { continue }
            }
            visible.append(ServerRow(
                server: server,
                rawName: raw,
                isFavourite: favourites[server.id] != nil,
                isSilent: isSilent,
                isUnconfirmed: !isSilent && server.isUnconfirmed,
                matchedPlayer: matchedPlayer,
                address: nameCounts[name, default: 0] > 1 ? server.hostname : nil,
                gameName: gameNames[server.id],
                nameKey: name.lowercased()))
        }

        // The address breaks ties, so equal rows never swap places.
        visible.sort { $0.id < $1.id }
        visible.sort(using: options.order)
        // Fake servers claim the most players, so they would always be on top.
        if options.order.first?.keyPath == \ServerRow.players {
            visible = visible.filter { !$0.isUnconfirmed } + visible.filter(\.isUnconfirmed)
        }
        if let held = options.heldOrder {
            let known = visible.filter { held[$0.id] != nil }.sorted { held[$0.id]! < held[$1.id]! }
            visible = known + visible.filter { held[$0.id] == nil }
        }
        rows = visible

        let live = all.filter { !catalog.silent.contains($0.id) }
        peopleCount = catalog.peopleCount
        occupiedCount = catalog.occupied.count
        modes = Set(live.map(\.modeLabel)).union(filter.mode.map { [$0] } ?? []).filter { !$0.isEmpty }.sorted()
    }
}
