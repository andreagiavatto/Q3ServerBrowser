//
//  Preferences.swift
//  Q3ServerBrowser
//

import Foundation
import Combine
import GameServerQueryLibrary

/// A server the user starred, with enough to show it before it answers.
struct Favourite: Codable, Equatable, Identifiable {
    /// `SupportedGames.storageKey`.
    let game: String
    /// "ip:port", the same as `Server.id`.
    let address: String
    /// The last known name, with its colour codes.
    var name: String

    var id: String { address }

    /// The server to query, or `nil` when the saved address is damaged.
    var server: Server? {
        let parts = address.split(separator: ":")
        guard parts.count == 2, UInt16(parts[1]) != nil else { return nil }
        return Server(ip: String(parts[0]), port: String(parts[1]))
    }
}

/// Choices kept between launches.
@MainActor
final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    /// Called after any choice changes.
    var onChange: (() -> Void)?

    @Published var favourites: [Favourite] { didSet { save(favourites, "favourites"); onChange?() } }
    @Published var lastSection: String? { didSet { defaults.set(lastSection, forKey: "lastSection"); onChange?() } }
    @Published var hasRoom: Bool { didSet { defaults.set(hasRoom, forKey: "filterHasRoom"); onChange?() } }
    @Published var lowPing: Bool { didSet { defaults.set(lowPing, forKey: "filterLowPing"); onChange?() } }
    @Published var noPassword: Bool { didSet { defaults.set(noPassword, forKey: "filterNoPassword"); onChange?() } }
    @Published var colouredNames: Bool { didSet { defaults.set(colouredNames, forKey: "colouredNames"); onChange?() } }
    /// Stored as the ones turned off, so master servers added later start on.
    @Published private(set) var disabledMasters: Set<MasterServer.ID> {
        didSet { defaults.set(disabledMasters.sorted(), forKey: "disabledMasters"); onChange?() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favourites = defaults.data(forKey: "favourites")
            .flatMap { try? JSONDecoder().decode([Favourite].self, from: $0) } ?? []
        lastSection = defaults.string(forKey: "lastSection")
        hasRoom = defaults.bool(forKey: "filterHasRoom")
        lowPing = defaults.bool(forKey: "filterLowPing")
        noPassword = defaults.bool(forKey: "filterNoPassword")
        colouredNames = defaults.object(forKey: "colouredNames") as? Bool ?? true
        disabledMasters = Set(defaults.stringArray(forKey: "disabledMasters") ?? [])
    }

    private func save<Value: Encodable>(_ value: Value, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    // MARK: - Master servers

    func enabledMasters(for game: SupportedGames) -> [MasterServer] {
        let all = Game(type: game).masterServers
        let enabled = all.filter { !disabledMasters.contains($0.id) }
        return enabled.isEmpty ? all : enabled
    }

    func isEnabled(_ master: MasterServer, for game: SupportedGames) -> Bool {
        enabledMasters(for: game).contains { $0.id == master.id }
    }

    /// Turning off a game's last master server is ignored.
    func setEnabled(_ isOn: Bool, _ master: MasterServer, for game: SupportedGames) {
        if isOn {
            disabledMasters.remove(master.id)
        } else if enabledMasters(for: game).contains(where: { $0.id != master.id }) {
            disabledMasters.insert(master.id)
        }
    }

    // MARK: - Servers that answered last time

    /// Checked first on the next refresh, because silent servers are what makes one slow.
    func knownAddresses(for game: SupportedGames) -> Set<Server.ID> {
        Set(defaults.stringArray(forKey: "known.\(game.storageKey)") ?? [])
    }

    func setKnownAddresses(_ addresses: Set<Server.ID>, for game: SupportedGames) {
        defaults.set(addresses.sorted(), forKey: "known.\(game.storageKey)")
    }
}
