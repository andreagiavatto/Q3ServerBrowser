//
//  ServerPresentation.swift
//  Q3ServerBrowser
//
//  Display helpers shared by the list and the details, so thresholds and
//  labels are defined in one place.
//

import Foundation
import GameServerQueryLibrary

enum PingThreshold {
    /// Ping at or above this is shown in orange, and left out by "Ping under 80".
    static let warning = 80
    /// Ping at or above this is shown in red.
    static let critical = 150
}

extension SupportedGames {
    /// Identifies the game in saved settings, so it must never change.
    var storageKey: String {
        switch self {
        case .quake3: return "quake3"
        case .urbanTerror: return "urbanTerror"
        }
    }
}

extension Server {
    var displayName: String { name.isEmpty ? hostname : name }

    var currentPlayerCount: Int { Int(currentPlayers) ?? 0 }
    var maxPlayerCount: Int { Int(maxPlayers) ?? 0 }

    /// Players without bots, when the server reports them.
    var peopleCount: Int { min(humanPlayers ?? currentPlayerCount, currentPlayerCount) }

    /// Nobody to play with: a server with only bots counts as empty.
    var isEmptyServer: Bool { peopleCount == 0 }
    /// Claims to have players but has never sent its details, as fake servers do.
    var isUnconfirmed: Bool { rules.isEmpty && !isEmptyServer }
    var isFullServer: Bool { maxPlayerCount > 0 && currentPlayerCount >= maxPlayerCount }

    /// Short mode name, or an empty string when the mode is unknown.
    var modeLabel: String {
        switch gametype {
        case "ffa": return "FFA"
        case "tourney": return "1v1"
        case "tdm": return "TDM"
        case "ctf": return "CTF"
        case "ca": return "CA"
        case "1fctf": return "1FCTF"
        case "overload": return "OL"
        case "harvester": return "HV"
        case "lms": return "LMS"
        case "ts": return "TS"
        case "ftl": return "FTL"
        case "cah": return "CAH"
        case "bomb": return "Bomb"
        case "jump": return "Jump"
        case "freeze": return "Freeze"
        case "gungame": return "GG"
        default: return ""
        }
    }

    /// The mod name, or an empty string for the default `baseq3`.
    var displayMod: String { mod == "baseq3" ? "" : mod }

    /// What to paste in the game's console to join.
    var connectCommand: String { "/connect \(hostname)" }

    func rule(_ keys: String...) -> String? {
        rules.first { keys.contains($0.key.lowercased()) }?.value
    }

    /// False when the server hasn't said, which can happen for an empty one.
    var isPasswordProtected: Bool { needsPassword ?? (rule("g_needpass") == "1") }

    /// Time limit in minutes, when the server sets one.
    var timeLimit: Int? {
        guard let value = rule("timelimit", "g_timelimit").flatMap({ Int($0) }), value > 0 else { return nil }
        return value
    }

    /// Capture limit for CTF, frag limit otherwise, when the server sets one.
    var scoreLimit: (value: Int, label: String)? {
        if gametype == "ctf" {
            guard let caps = rule("capturelimit").flatMap({ Int($0) }), caps > 0 else { return nil }
            return (caps, caps == 1 ? "cap" : "caps")
        }
        guard let frags = rule("fraglimit").flatMap({ Int($0) }), frags > 0 else { return nil }
        return (frags, frags == 1 ? "frag" : "frags")
    }

    /// True when the server reports team scores (some mods don't).
    var hasTeamScores: Bool {
        isATeamMode && rule("score_red") != nil && rule("score_blue") != nil
    }
}
