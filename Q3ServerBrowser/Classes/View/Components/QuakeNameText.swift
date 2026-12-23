//
//  QuakeNameText.swift
//  Q3ServerBrowser
//

import SwiftUI
import GameServerQueryLibrary

/// A server or player name in its Quake colours, or plain when they are turned
/// off or would be unreadable on the selection highlight.
struct QuakeNameText: View {
    let rawName: String
    var placeholder = "(unnamed)"

    @EnvironmentObject private var preferences: Preferences
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        Text(name)
    }

    private var name: AttributedString {
        let runs = QuakeName.runs(rawName)
        guard !runs.isEmpty else { return AttributedString(placeholder) }
        let isColoured = preferences.colouredNames && backgroundProminence != .increased

        return runs.reduce(into: AttributedString()) { result, run in
            var part = AttributedString(run.text)
            if isColoured, let colour = run.colour.flatMap(Color.quake) {
                part.foregroundColor = colour
            }
            result += part
        }
    }
}
