//
//  ServersView.swift
//  Q3ServerBrowser
//
//  Created by Andrea G on 15/04/2022.
//

import SwiftUI
import GameServerQueryLibrary

struct ServersView: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        VStack(spacing: 0) {
            FilterBar()
            progressLine
            if model.state.didFail, !model.state.catalog.isEmpty { failureNotice }
            table
                .overlay { emptyState }
            if showsEmptyToggle { emptyToggle }
        }
        .searchable(text: $model.search, prompt: "Server, map, mod or player")
    }

    // MARK: - Table

    private var table: some View {
        Table(model.listing.rows, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("") { row in
                favouriteButton(row)
            }
            .width(22)

            TableColumn("Server", value: \.nameKey) { row in
                nameCell(row)
            }
            .width(min: 160, ideal: 320)

            TableColumn("Mode", value: \.mode) { row in
                Text(row.mode.isEmpty ? "—" : row.mode)
                    .foregroundStyle(style(row))
            }
            .width(min: 44, ideal: 56, max: 76)

            TableColumn("Map", value: \.map) { row in
                Text(row.map)
                    .lineLimit(1)
                    .foregroundStyle(style(row))
            }
            .width(min: 80, ideal: 130)

            TableColumn("Players", value: \.players) { row in
                playersCell(row)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 64, ideal: 68, max: 84)

            TableColumn("Ping", value: \.ping) { row in
                PingBadge(ping: row.isSilent ? 0 : row.server.pingInt)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 40, ideal: 48, max: 64)
        }
        .tableStyle(.inset)
        .contextMenu(forSelectionType: ServerRow.ID.self) { ids in
            if let row = model.listing.rows.first(where: { ids.contains($0.id) }) {
                Button("Copy Connect Command") { Pasteboard.copy(row.server.connectCommand) }
                Button("Copy Address") { Pasteboard.copy(row.server.hostname) }
                Divider()
                Button(row.isFavourite ? "Remove from Favourites" : "Add to Favourites") {
                    model.toggleFavourite(row)
                }
            }
        }
        .copyable(model.selectedRow.map { [$0.server.connectCommand] } ?? [])
    }

    private func isDimmed(_ row: ServerRow) -> Bool {
        row.isSilent || row.isUnconfirmed || row.server.isEmptyServer
    }

    private func style(_ row: ServerRow) -> HierarchicalShapeStyle {
        isDimmed(row) ? .secondary : .primary
    }

    private func favouriteButton(_ row: ServerRow) -> some View {
        Button {
            model.toggleFavourite(row)
        } label: {
            Image(systemName: row.isFavourite ? "star.fill" : "star")
                .foregroundStyle(row.isFavourite ? .primary : .tertiary)
        }
        .buttonStyle(.borderless)
        .help(row.isFavourite ? "Remove from Favourites" : "Add to Favourites")
        .accessibilityLabel(row.isFavourite
            ? "Remove \(row.rawName.q3Cleaned) from Favourites"
            : "Add \(row.rawName.q3Cleaned) to Favourites")
    }

    private func nameCell(_ row: ServerRow) -> some View {
        HStack(spacing: 6) {
            QuakeNameText(rawName: row.rawName, placeholder: row.server.hostname)
                .lineLimit(1)
                .fontWeight(isDimmed(row) ? .regular : .medium)
                .opacity(isDimmed(row) ? 0.7 : 1)
                .layoutPriority(1)
            if row.server.isPasswordProtected {
                Image(systemName: "lock.fill")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .help("Password protected")
                    .accessibilityLabel("Password protected")
            }
            if let note = note(for: row) {
                Text(note)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func note(for row: ServerRow) -> String? {
        if row.isSilent { return "Not answering" }
        if let player = row.matchedPlayer { return "\(player.q3Cleaned) is here" }
        let parts = [row.isUnconfirmed ? "No details" : nil, row.gameName, row.address].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func playersCell(_ row: ServerRow) -> some View {
        if row.isSilent {
            Text("—")
                .foregroundStyle(.tertiary)
        } else {
            HStack(spacing: 0) {
                Text("\(row.server.currentPlayerCount)")
                    .fontWeight(isDimmed(row) ? .regular : .medium)
                    .foregroundStyle(row.server.isFullServer && !row.isUnconfirmed ? AnyShapeStyle(Color.red) : AnyShapeStyle(style(row)))
                Text("/\(row.server.maxPlayerCount)")
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
    }

    // MARK: - Around the table

    /// Always takes the same height, so the table doesn't jump when a refresh starts.
    private var progressLine: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.separator)
            if let progress = model.state.progress, progress.total > 0 {
                Rectangle()
                    .fill(.tint)
                    .frame(width: geometry.size.width * CGFloat(progress.checked) / CGFloat(progress.total))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }

    private var failureNotice: some View {
        HStack {
            Label("Couldn’t refresh. This list is from \(lastRefreshedTime).", systemImage: "wifi.exclamationmark")
            Spacer()
            Button("Try Again", action: model.refresh)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary)
    }

    private var lastRefreshedTime: String {
        model.state.lastRefreshed?.formatted(date: .omitted, time: .shortened) ?? "earlier"
    }

    private var showsEmptyToggle: Bool {
        model.section != .favourites
            && model.filter.trimmedSearch.isEmpty
            && model.listing.emptyCount > 0
    }

    private var emptyToggle: some View {
        let count = model.listing.emptyCount
        let verb = model.state.showsEmpty ? "Hide" : "Show"
        return VStack(spacing: 0) {
            Divider()
            Button("\(verb) \(count) empty \(count == 1 ? "server" : "servers")", action: model.toggleEmptyServers)
                .buttonStyle(.link)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
    }

    // MARK: - Nothing to list

    @ViewBuilder
    private var emptyState: some View {
        if !model.listing.rows.isEmpty {
            EmptyView()
        } else if model.section == .favourites, model.preferences.favourites.isEmpty {
            ContentUnavailableView("No favourites yet", systemImage: "star",
                                   description: Text("Star a server to keep it here."))
        } else if model.state.catalog.isEmpty {
            if model.state.didFail {
                ContentUnavailableView {
                    Label("Couldn’t load servers", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("None of the master servers answered. Check your connection.")
                } actions: {
                    Button("Try Again", action: model.refresh)
                }
            } else if model.state.progress != nil {
                ProgressView("Looking for servers…")
            } else {
                ContentUnavailableView("No servers found", systemImage: "server.rack",
                                       description: Text("The master servers answered, but no game server did."))
            }
        } else if model.filter.isActive {
            ContentUnavailableView {
                Label("Nothing matches", systemImage: "magnifyingglass")
            } description: {
                Text("No server fits this search and these filters.")
            } actions: {
                Button("Clear Search and Filters", action: model.clearFilters)
            }
        } else {
            ContentUnavailableView("Nobody is playing right now", systemImage: "moon.zzz")
        }
    }
}
