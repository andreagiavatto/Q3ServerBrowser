//
//  Q3ServerBrowser.swift
//  Q3ServerBrowser
//
//  Created by Andrea G on 14/04/2022.
//

import SwiftUI
import GameServerQueryLibrary

@main
struct Q3ServerBrowser: App {
    @StateObject private var preferences: Preferences
    @StateObject private var model: BrowserModel

    init() {
        let preferences = Preferences()
        _preferences = StateObject(wrappedValue: preferences)
        _model = StateObject(wrappedValue: BrowserModel(preferences: preferences))
    }

    var body: some Scene {
        Window("Q3ServerBrowser", id: "main") {
            MainView()
                .environmentObject(model)
                .environmentObject(preferences)
        }
        .defaultSize(width: 1240, height: 760)
        .commands {
            SidebarCommands()
            InspectorCommands()
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(preferences)
        }
    }
}
