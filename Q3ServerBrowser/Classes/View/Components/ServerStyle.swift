//
//  ServerStyle.swift
//  Q3ServerBrowser
//

import SwiftUI
import AppKit

/// Style for a ping value: tertiary when unknown, orange or red when high, secondary otherwise.
func pingStyle(for ping: Int) -> AnyShapeStyle {
    if ping <= 0 { return AnyShapeStyle(HierarchicalShapeStyle.tertiary) }
    if ping >= PingThreshold.critical { return AnyShapeStyle(Color.red) }
    if ping >= PingThreshold.warning { return AnyShapeStyle(Color.orange) }
    return AnyShapeStyle(HierarchicalShapeStyle.secondary)
}

extension Color {
    /// Quake 3's name colours, adjusted to stay readable in light and dark.
    /// Black (0) and white (7) use the normal text colour.
    static func quake(_ index: Int) -> Color? {
        switch index {
        case 1: return adaptive(light: 0xC02A1C, dark: 0xFF7568)
        case 2: return adaptive(light: 0x22762B, dark: 0x74D670)
        case 3: return adaptive(light: 0x806200, dark: 0xF0D44E)
        case 4: return adaptive(light: 0x2A56C6, dark: 0x86ACFF)
        case 5: return adaptive(light: 0x00707E, dark: 0x62D3DF)
        case 6: return adaptive(light: 0xA02F99, dark: 0xF090EA)
        default: return nil
        }
    }

    static let teamRed = adaptive(light: 0xC02A1C, dark: 0xFF7568)
    static let teamBlue = adaptive(light: 0x2A56C6, dark: 0x86ACFF)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: 1)
        })
    }
}

@MainActor
enum Pasteboard {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
