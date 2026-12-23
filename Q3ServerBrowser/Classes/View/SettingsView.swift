//
//  SettingsView.swift
//  Q3ServerBrowser
//

import SwiftUI
import GameServerQueryLibrary

struct SettingsView: View {
    @EnvironmentObject private var model: BrowserModel
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        Form {
            ForEach(SupportedGames.allCases, id: \.self) { game in
                Section {
                    ForEach(Game(type: game).masterServers) { master in
                        masterToggle(master, game: game)
                    }
                } header: {
                    Text("\(game.name) master servers")
                } footer: {
                    if game == SupportedGames.allCases.last {
                        Text("Their lists are combined, and repeated servers are shown once. Changes apply at the next refresh.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("List") {
                Toggle("Show names in their Quake colours", isOn: $preferences.colouredNames)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
    }

    private func masterToggle(_ master: MasterServer, game: SupportedGames) -> some View {
        let isOn = preferences.isEnabled(master, for: game)
        let isLastOne = isOn && preferences.enabledMasters(for: game).count == 1
        return Toggle(isOn: Binding(get: { isOn },
                                    set: { preferences.setEnabled($0, master, for: game) })) {
            Text(master.hostname)
            if isOn, model.silentMasters.contains(master.id) {
                Text("Didn’t answer the last refresh")
            }
        }
        .disabled(isLastOne)
        .help(isLastOne ? "At least one master server stays on" : master.description)
    }
}
