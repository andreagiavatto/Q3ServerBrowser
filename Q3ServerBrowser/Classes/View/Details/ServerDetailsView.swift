//
//  ServerDetailsView.swift
//  Q3ServerBrowser
//
//  Created by Andrea G on 15/04/2022.
//

import SwiftUI
import GameServerQueryLibrary

struct ServerDetailsView: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        if let row = model.selectedRow {
            VStack(spacing: 0) {
                ServerHeader(row: row)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if row.isSilent {
                            Text("This server isn’t answering.")
                                .foregroundStyle(.secondary)
                                .padding(16)
                        } else if row.isUnconfirmed {
                            Text("This server hasn’t sent its details.")
                                .foregroundStyle(.secondary)
                                .padding(16)
                        } else {
                            if row.server.hasTeamScores {
                                scoreboard(server: row.server)
                                Divider()
                            }
                            PlayersView(server: row.server, search: model.filter.trimmedSearch)
                        }
                        Divider()
                            .padding(.top, 8)
                        ServerSettingsList(rules: row.server.rules)
                    }
                }
            }
            // A new server starts with its own state, such as "Copied".
            .id(row.id)
        } else {
            ContentUnavailableView(
                "Select a Server",
                systemImage: "list.bullet.rectangle",
                description: Text("Choose a server from the list to see who is playing.")
            )
        }
    }

    private func scoreboard(server: Server) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Red")
                .fontWeight(.semibold)
                .foregroundStyle(Color.teamRed)
            Text(server.teamRed?.score ?? "–")
                .font(.title.weight(.semibold))
            Spacer()
            Text(server.teamBlue?.score ?? "–")
                .font(.title.weight(.semibold))
            Text("Blue")
                .fontWeight(.semibold)
                .foregroundStyle(Color.teamBlue)
        }
        .monospacedDigit()
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Header

private struct ServerHeader: View {
    let row: ServerRow

    private enum Copied { case command, address }
    @State private var copied: Copied?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    QuakeNameText(rawName: row.rawName, placeholder: row.server.hostname)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .textSelection(.enabled)
                    if row.server.isPasswordProtected {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                            .help("Password protected")
                            .accessibilityLabel("Password protected")
                    }
                }
                Text(summary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: 8) {
                Button {
                    copy(row.server.connectCommand, as: .command)
                } label: {
                    Text(copied == .command ? "Copied" : "Copy Connect Command")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    copy(row.server.hostname, as: .address)
                } label: {
                    // The longer label sets the width, so the buttons don't move.
                    Text("Copy Address")
                        .opacity(copied == .address ? 0 : 1)
                        .overlay { if copied == .address { Text("Copied") } }
                }
            }
            .controlSize(.large)

            Text(row.server.connectCommand)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .task(id: copied) {
            guard copied != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = nil }
        }
    }

    private var summary: String {
        let server = row.server
        var parts = [server.modeLabel, server.map, server.displayMod]
        if let limit = server.timeLimit { parts.append("\(limit) min") }
        if let limit = server.scoreLimit { parts.append("\(limit.value) \(limit.label)") }
        if !row.isSilent {
            parts.append("\(server.currentPlayerCount)/\(server.maxPlayerCount) players")
            if server.pingInt > 0 { parts.append("\(server.pingInt) ms") }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func copy(_ text: String, as kind: Copied) {
        Pasteboard.copy(text)
        copied = kind
    }
}

// MARK: - Server settings

private struct ServerSettingsList: View {
    let rules: [Setting]

    @State private var isExpanded = false
    @State private var filter = ""

    private var filtered: [Setting] {
        rules
            .filter {
                filter.isEmpty
                    || $0.key.localizedCaseInsensitiveContains(filter)
                    || $0.value.localizedCaseInsensitiveContains(filter)
            }
            .sorted { $0.key < $1.key }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CollapsibleHeader(title: "Server settings", count: rules.count, isExpanded: $isExpanded)

            if isExpanded {
                TextField("Filter settings", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)

                ForEach(filtered) { setting in
                    HStack(alignment: .firstTextBaseline) {
                        Text(setting.key)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(setting.value.q3Cleaned)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.callout)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 3)
                }
                .padding(.bottom, 8)
            }
        }
    }
}
