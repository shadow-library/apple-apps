import Foundation

/// A text field's words beside what is stored. What arrives from elsewhere shows at once, unless the owner is in the middle of changing it.
nonisolated struct EditedText: Equatable {
  var text: String
  private(set) var stored: String

  init(_ stored: String) {
    text = stored
    self.stored = stored
  }

  var isChanged: Bool { text != stored }

  /// What was written comes back without the spaces around it. They stay in the field, or a pause after a word would eat the space before the next one.
  mutating func receive(_ value: String) {
    let isOwn = value == text.trimmingCharacters(in: .whitespacesAndNewlines)
    if isOwn {
      stored = text
      return
    }
    if !isChanged { text = value }
    stored = value
  }

  /// The words to write, once; nil when nothing changed.
  mutating func take() -> String? {
    guard isChanged else { return nil }
    stored = text
    return text
  }
}
