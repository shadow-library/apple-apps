import SwiftUI

/// Keys that arrive as different characters on different keyboards.
nonisolated enum GridKey {
  /// What a Mac sends for Tab with Shift held.
  static let backTab = KeyEquivalent("\u{19}")

  /// Backspace and Forward Delete, on the Mac and on the iPad.
  static func isDelete(_ key: KeyEquivalent) -> Bool { ["\u{8}", "\u{7F}", "\u{F728}"].contains(key.character) }

  /// The words a key press writes; nil for a command and for keys that only do something, which arrive as control characters or in a range of their own.
  static func typed(_ press: KeyPress) -> String? { typed(press.characters, press.modifiers) }

  static func typed(_ characters: String, _ modifiers: EventModifiers) -> String? {
    guard modifiers.isDisjoint(with: [.command, .control]), !characters.isEmpty else { return nil }
    let writes = characters.unicodeScalars.allSatisfy { scalar in
      !scalar.properties.generalCategory.isControl && !(0xF700...0xF8FF).contains(scalar.value)
    }
    return writes && !characters.allSatisfy(\.isWhitespace) ? characters : nil
  }
}

nonisolated extension Unicode.GeneralCategory {
  fileprivate var isControl: Bool { self == .control || self == .format || self == .unassigned }
}
