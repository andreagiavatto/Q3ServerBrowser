//
//  ServerListTests.swift
//  Q3ServerBrowserTests
//

import Foundation
import Testing
import GameServerQueryLibrary
@testable import Q3ServerBrowser

func makeServer(_ number: Int, name: String? = nil, players: Int = 0, max: Int = 16, bots: Int? = nil,
                mode: String = "0", map: String = "q3dm17", ping: Int = 40,
                playerNames: [String] = [], rules: [Setting] = [Setting(key: "timelimit", value: "15")]) -> Server {
    var info = ["hostname": name ?? "Server \(number)", "mapname": map, "sv_maxclients": "\(max)",
                "clients": "\(players)", "gametype": mode]
    if let bots { info["g_humanplayers"] = "\(players - bots)" }
    var server = Server(ip: "10.0.0.\(number)", port: "27960", info: info, ping: ping)
    server.players = playerNames.compactMap { Player(line: "1 20 \"\($0)\"") }
    server.rules = rules
    return server
}

@Suite("Quake names")
struct QuakeNameTests {
    @Test("Runs carry their colour")
    func runs() {
        #expect(QuakeName.runs("^1Red^7Baron x") == [.init(text: "Red", colour: 1), .init(text: "Baron x", colour: 7)])
        #expect(QuakeName.runs("plain") == [.init(text: "plain", colour: nil)])
    }

    @Test("The text always matches the library's clean name", arguments: [
        "^1Red^7Baron", "  ^2  spaced ^3  out  ", "^^1Bob", "^xFF8800Orange", "^xyz", "a^", "^", "",
        "****2026 FREE", "^1", "tab\there", "bell\u{07}s", "^#odd^!ones", "é^4ü", "^bLetter", "^xFF88"
    ])
    func matchesLibrary(raw: String) {
        #expect(QuakeName.runs(raw).map(\.text).joined() == raw.q3Cleaned)
    }
}

@Suite("Server catalogue")
struct ServerCatalogTests {
    @Test("A refresh removes nothing until it ends")
    func updatesInPlace() {
        var catalog = ServerCatalog()
        catalog.beginRefresh()
        catalog.receive(makeServer(1)); catalog.receive(makeServer(2)); catalog.receive(makeServer(3))
        catalog.finishRefresh(keeping: [])

        catalog.beginRefresh()
        catalog.receive(makeServer(1, players: 5))
        #expect(catalog.servers.count == 3)

        #expect(catalog.servers["10.0.0.1:27960"]?.currentPlayerCount == 5)
    }

    /// Runs one refresh in which only these servers answer.
    private func refresh(_ catalog: inout ServerCatalog, answering servers: [Server], keeping: [Server] = []) {
        catalog.beginRefresh()
        servers.forEach { catalog.receive($0) }
        catalog.finishRefresh(keeping: keeping)
    }

    @Test("A server is dropped only after missing two refreshes in a row")
    func missedRefreshes() {
        var catalog = ServerCatalog()
        refresh(&catalog, answering: [makeServer(1), makeServer(2, players: 3)])

        refresh(&catalog, answering: [makeServer(1)])
        #expect(catalog.servers["10.0.0.2:27960"]?.currentPlayerCount == 3)
        #expect(catalog.silent.isEmpty)

        refresh(&catalog, answering: [makeServer(1)])
        #expect(Set(catalog.servers.keys) == ["10.0.0.1:27960"])
    }

    @Test("Any answer starts the count again", arguments: [false, true])
    func answerResetsMisses(whenSelected: Bool) {
        var catalog = ServerCatalog()
        refresh(&catalog, answering: [makeServer(1)])
        refresh(&catalog, answering: [])
        if whenSelected { catalog.update(makeServer(1)) } else { refresh(&catalog, answering: [makeServer(1)]) }
        refresh(&catalog, answering: [])
        #expect(catalog.servers.count == 1)
    }

    @Test("A favourite or selected server becomes silent after two misses")
    func keptServer() {
        var catalog = ServerCatalog()
        refresh(&catalog, answering: [makeServer(1)])
        refresh(&catalog, answering: [], keeping: [makeServer(1)])
        #expect(catalog.silent.isEmpty)
        refresh(&catalog, answering: [], keeping: [makeServer(1)])
        #expect(catalog.silent == ["10.0.0.1:27960"])
        refresh(&catalog, answering: [], keeping: [makeServer(1)])
        #expect(catalog.silent == ["10.0.0.1:27960"])
        refresh(&catalog, answering: [])
        #expect(catalog.isEmpty)
    }

    @Test("A favourite that was never seen is silent straight away")
    func unseenFavourite() {
        var catalog = ServerCatalog()
        refresh(&catalog, answering: [], keeping: [makeServer(1)])
        #expect(catalog.silent == ["10.0.0.1:27960"])
    }

    @Test("Details lost in one refresh are kept from the one before")
    func keepsDetails() {
        var catalog = ServerCatalog()
        refresh(&catalog, answering: [makeServer(1, players: 2, playerNames: ["Monk"])])
        refresh(&catalog, answering: [makeServer(1, players: 4, rules: [])])
        let server = catalog.servers["10.0.0.1:27960"]
        #expect(server?.currentPlayerCount == 4)
        #expect(server?.players.map(\.name) == ["Monk"])
        #expect(server?.isUnconfirmed == false)
    }

    @Test("A server that answers again is no longer silent")
    func comesBack() {
        var catalog = ServerCatalog()
        catalog.beginRefresh()
        catalog.finishRefresh(keeping: [makeServer(1)])
        catalog.update(makeServer(1))
        #expect(catalog.silent.isEmpty)
    }
}

@Suite("Server listing")
struct ServerListingTests {
    private func catalog(_ servers: [Server], silent: [Server] = []) -> ServerCatalog {
        var catalog = ServerCatalog()
        catalog.beginRefresh()
        servers.forEach { catalog.receive($0) }
        catalog.finishRefresh(keeping: silent)
        return catalog
    }

    private func listing(_ servers: [Server], silent: [Server] = [], _ options: ServerListing.Options = .init()) -> ServerListing {
        ServerListing(catalog: catalog(servers, silent: silent), favourites: [:], options: options)
    }

    private func names(_ listing: ServerListing) -> [String] { listing.rows.map(\.rawName) }

    @Test("Busiest first, with empty and bot-only servers folded away")
    func defaultList() {
        let result = listing([makeServer(1, players: 2), makeServer(2), makeServer(3, players: 9),
                              makeServer(4, players: 4, bots: 4)])
        #expect(names(result) == ["Server 3", "Server 1"])
        #expect(result.emptyCount == 2)
        #expect(result.peopleCount == 11)
        #expect(result.occupiedCount == 2)
    }

    @Test("Empty servers show when asked for, when selected and when searched")
    func emptyServers() {
        let servers = [makeServer(1, players: 2), makeServer(2)]
        #expect(names(listing(servers, .init(showsEmpty: true))).count == 2)
        #expect(names(listing(servers, .init(selection: "10.0.0.2:27960"))).count == 2)
        #expect(names(listing(servers, .init(filter: .init(search: "Server 2")))) == ["Server 2"])
    }

    @Test("Filters combine")
    func filters() {
        let servers = [
            makeServer(1, players: 16, mode: "4"), makeServer(2, players: 3, mode: "4", ping: 80),
            makeServer(3, players: 3, mode: "4", rules: [Setting(key: "g_needpass", value: "1")]),
            makeServer(4, players: 3, mode: "4"), makeServer(5, players: 3, mode: "3"),
            makeServer(6, players: 3, mode: "4", ping: 0)
        ]
        let filter = ServerFilter(mode: "CTF", hasRoom: true, lowPing: true, noPassword: true)
        #expect(names(listing(servers, .init(filter: filter))) == ["Server 4"])
    }

    @Test("Search says which player matched, ignoring colours and case")
    func playerSearch() {
        let result = listing([makeServer(1, players: 1, playerNames: ["^1Rail^7Monk"]), makeServer(2, players: 1)],
                             .init(filter: .init(search: " railmonk ")))
        #expect(result.rows.map(\.matchedPlayer) == ["^1Rail^7Monk"])
    }

    @Test("Only servers sharing a name show their address")
    func sharedNames() {
        let result = listing([makeServer(1, name: "^1FREE", players: 3), makeServer(2, name: "FREE", players: 2),
                              makeServer(3, players: 1)])
        #expect(result.rows.map(\.address) == ["10.0.0.1:27960", "10.0.0.2:27960", nil])
    }

    @Test("Rows keep their place while a refresh runs")
    func heldOrder() {
        let held = ["10.0.0.1:27960": 0, "10.0.0.2:27960": 1, "10.0.0.3:27960": 2]
        let servers = [makeServer(1), makeServer(2, players: 9), makeServer(3, players: 4), makeServer(4, players: 12)]
        #expect(names(listing(servers, .init(heldOrder: held))) == ["Server 1", "Server 2", "Server 3", "Server 4"])
    }

    @Test("A silent server stays, but its players aren't counted")
    func silentServer() {
        let result = listing([makeServer(1, players: 2)], silent: [makeServer(2, players: 8)])
        #expect(names(result) == ["Server 1", "Server 2"])
        #expect(result.rows.map(\.isSilent) == [false, true])
        #expect(result.peopleCount == 2)
    }

    @Test("A server that never sent its details isn't counted and goes last", arguments: [SortOrder.reverse, .forward])
    func unconfirmedServer(direction: SortOrder) {
        let servers = [makeServer(1, players: 2), makeServer(2, players: 52, max: 64, rules: []), makeServer(3)]
        let order = [KeyPathComparator(\ServerRow.players, order: direction), KeyPathComparator(\ServerRow.nameKey)]
        let result = listing(servers, .init(showsEmpty: true, order: order))
        #expect(names(result).last == "Server 2")
        #expect(result.rows.map(\.isUnconfirmed) == [false, false, true])
        #expect(result.peopleCount == 2)
        #expect(result.occupiedCount == 1)
        #expect(result.emptyCount == 1)
        #expect(catalog(servers).peopleCount == 2)
    }

    @Test("A server without details can still be searched for")
    func searchUnconfirmed() {
        let result = listing([makeServer(1, players: 9, rules: [])], .init(filter: .init(search: "server 1")))
        #expect(names(result) == ["Server 1"])
    }

    @Test("A password shows from the info reply or the settings")
    func password() {
        func server(info: String?, rule: String?) -> Server {
            var values = ["hostname": "A", "mapname": "q3dm17", "sv_maxclients": "8", "clients": "0", "gametype": "0"]
            values["g_needpass"] = info
            var server = Server(ip: "10.0.0.1", port: "27960", info: values)
            server.rules = rule.map { [Setting(key: "g_needpass", value: $0)] } ?? []
            return server
        }
        #expect(server(info: "1", rule: nil).isPasswordProtected)
        #expect(server(info: nil, rule: "1").isPasswordProtected)
        #expect(!server(info: "0", rule: "1").isPasswordProtected)
        #expect(!server(info: nil, rule: nil).isPasswordProtected)
    }

    @Test("Unknown pings sort last")
    func unknownPing() {
        let order = [KeyPathComparator(\ServerRow.ping)]
        let result = listing([makeServer(1, players: 1, ping: 0), makeServer(2, players: 1, ping: 90)], .init(order: order))
        #expect(names(result) == ["Server 2", "Server 1"])
    }

    @Test("The chosen mode stays on offer when no server plays it")
    func chosenMode() {
        #expect(listing([makeServer(1, players: 1)], .init(filter: .init(mode: "CTF"))).modes == ["CTF", "FFA"])
    }
}
