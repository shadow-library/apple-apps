/// What a change of the title's field means.
nonisolated enum TitleInput: Equatable {
  case words(String)
  /// Return, and nothing else, was typed.
  case leaves

  init(_ new: String, from old: String) {
    guard new.contains(where: \.isNewline) else {
      self = .words(new)
      return
    }
    self = new.filter({ !$0.isNewline }) == old && new.count == old.count + 1 ? .leaves : .words(Self.joined(new))
  }

  /// Pasted lines become one.
  private static func joined(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ") }
}
