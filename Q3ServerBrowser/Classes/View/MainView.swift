//
//  MainView.swift
//  Q3ServerBrowser
//
//  Created by Andrea G on 14/04/2022.
//

import SwiftUI
import GameServerQueryLibrary

struct MainView: View {
    @EnvironmentObject private var model: BrowserModel

    @AppStorage("showsDetails") private var showsDetails = true

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            ServersView()
                .frame(minWidth: 550)
                .navigationTitle(model.section.title)
                .navigationSubtitle(subtitle)
                .inspector(isPresented: $showsDetails) {
                    ServerDetailsView()
                        .inspectorColumnWidth(min: 290, ideal: 340, max: 460)
                }
                .toolbar {
                    ToolbarItemGroup {
                        Button(action: model.refresh) {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .keyboardShortcut("r", modifiers: .command)
                        .help("Refresh servers (⌘R)")
                        .disabled(model.state.progress != nil)

                        Button {
                            showsDetails.toggle()
                        } label: {
                            Label("Details", systemImage: "sidebar.trailing")
                        }
                        .help(showsDetails ? "Hide details" : "Show details")
                    }
                }
        }
        .onAppear(perform: model.refreshIfNeeded)
    }

    private var subtitle: String {
        guard !model.state.catalog.isEmpty else { return "" }
        let servers = model.listing.occupiedCount
        return "\(model.listing.peopleCount) playing on \(servers) \(servers == 1 ? "server" : "servers")"
    }
}
