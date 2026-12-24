import FolioCore
import Foundation

/// What to offer while the name of a tag is typed: the tags there are, and a new one when none has that name.
nonisolated struct TagSuggestions: Equatable {
  enum Row: Equatable, Identifiable {
    case tag(TagRecord)
    case create(String)

    var id: String {
      switch self {
      case .tag(let tag): tag.id.text
      case .create: "new"
      }
    }
  }

  let rows: [Row]
  /// The row Return takes when no other is chosen: the tag of that name, one that begins with it, or else the new one, so that a new name is not mistaken for part of
  /// another.
  let best: Int?

  init(for text: String, in list: TagList?, without used: Set<TagID>, limit: Int = 6) {
    let name = Self.name(text)
    guard let list else {
      rows = []
      best = nil
      return
    }
    guard !name.isEmpty else {
      let common = list.items.filter { !used.contains($0.id) }.sorted { $0.pageCount > $1.pageCount }
      rows = common.prefix(limit).map { .tag($0.tag) }
      best = nil
      return
    }
    let exact = list.tag(named: name)
    let found = list.matching(name).filter { !used.contains($0.id) && $0.id != exact?.id }
    let offered = exact.map { used.contains($0.id) ? [] : [$0] } ?? []
    let tags = Array((offered + found).prefix(limit))
    rows = tags.map(Row.tag) + (exact == nil ? [.create(name)] : [])
    let beginsWithName = tags.first?.name.range(of: name, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
    best = rows.isEmpty ? nil : !offered.isEmpty || beginsWithName ? 0 : rows.count - 1
  }

  /// Many write a tag with its sign, which is not part of the name.
  static func name(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.hasPrefix("#") ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed
  }
}

/// A text field says nothing when Backspace is pressed while it is empty, so an empty one holds a space without width that Backspace can take away.
nonisolated enum EmptyFieldText {
  static let empty = "\u{200B}"

  static func text(in raw: String) -> String { raw.replacing(empty, with: "") }

  /// Whether Backspace was pressed in a field that had no text.
  static func isBackspace(_ raw: String, after old: String) -> Bool { raw.isEmpty && old == empty }

  static func raw(for text: String) -> String { text.isEmpty ? empty : text }
}
