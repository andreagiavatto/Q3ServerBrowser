//
//  Sidebar.swift
//  Q3ServerBrowser
//
//  Created by Andrea G on 14/04/2022.
//

import SwiftUI
import GameServerQueryLibrary

/// The games, with how many people are playing each, and the user's favourites.
struct Sidebar: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        List(selection: selection) {
            Section {
                ForEach(SupportedGames.allCases, id: \.self) { row(.game($0)) }
            }
            Section {
                row(.favourites)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    /// Clicking empty space would clear a list's selection; the section stays instead.
    private var selection: Binding<BrowserSection?> {
        Binding(get: { model.section }, set: { if let section = $0 { model.select(section) } })
    }

    private func row(_ section: BrowserSection) -> some View {
        Text(section.title)
            .lineLimit(1)
            .badge(model.badge(for: section))
            .tag(section)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let status {
                Text(status)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var status: String? {
        if let progress = model.state.progress {
            return progress.total == 0
                ? "Getting the server list…"
                : "Checking \(progress.checked) of \(progress.total)"
        }
        return model.state.lastRefreshed.map { "Updated \($0.formatted(date: .omitted, time: .shortened))" }
    }
}
