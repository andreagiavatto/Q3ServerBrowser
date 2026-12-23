//
//  QuakeName.swift
//  Q3ServerBrowser
//

import Foundation
import GameServerQueryLibrary

/// Splits a name such as `^1Red^7Baron` into runs of one colour each.
enum QuakeName {
    struct Run: Equatable {
        var text: String
        /// 0–7 as in Quake 3, or `nil` for the normal text colour.
        var colour: Int?
    }

    /// The joined text always equals the library's `q3Cleaned`.
    static func runs(_ raw: String) -> [Run] {
        let characters = Array(raw.unicodeScalars)
        var runs: [Run] = []
        var colour: Int?
        var pendingSpace = false
        var index = 0

        while index < characters.count {
            let character = characters[index]
            if character == "^" {
                while index < characters.count, characters[index] == "^" { index += 1 }
                guard index < characters.count else { break }
                let code = characters[index]
                if code == "x", index + 6 < characters.count,
                   characters[(index + 1)...(index + 6)].allSatisfy(isHexDigit) {
                    // CPMA's exact colours have no readable light and dark pair.
                    colour = nil
                    index += 7
                } else if isLetterOrDigit(code) {
                    // Quake 3 keeps the low three bits, so letters are colours too.
                    colour = (Int(code.value) - 48) & 7
                    index += 1
                }
                continue
            }
            index += 1
            if character.properties.isWhitespace {
                pendingSpace = true
                continue
            }
            if CharacterSet.controlCharacters.contains(character) { continue }

            let text = (pendingSpace && !runs.isEmpty ? " " : "") + String(character)
            pendingSpace = false
            if let last = runs.last, last.colour == colour {
                runs[runs.count - 1].text += text
            } else {
                runs.append(Run(text: text, colour: colour))
            }
        }
        return runs
    }

    private static func isHexDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && scalar.properties.isASCIIHexDigit
    }

    private static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
    }
}
