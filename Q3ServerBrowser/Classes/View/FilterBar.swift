//
//  FilterBar.swift
//  Q3ServerBrowser
//

import SwiftUI

/// One mode at a time, then the filters that combine with it.
struct FilterBar: View {
    @EnvironmentObject private var model: BrowserModel
    @EnvironmentObject private var preferences: Preferences

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip("All", isOn: modeBinding(nil))
                ForEach(model.listing.modes, id: \.self) { mode in
                    chip(mode, isOn: modeBinding(mode))
                }
                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 4)
                chip("Has room", isOn: $preferences.hasRoom)
                chip("Ping under \(PingThreshold.warning)", isOn: $preferences.lowPing)
                chip("No password", isOn: $preferences.noPassword)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
    }

    private func chip(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(.button)
            .buttonBorderShape(.capsule)
            .fixedSize()
    }

    /// Choosing the active mode again goes back to all modes.
    private func modeBinding(_ mode: String?) -> Binding<Bool> {
        Binding(get: { model.filter.mode == mode },
                set: { model.setMode($0 ? mode : nil) })
    }
}
