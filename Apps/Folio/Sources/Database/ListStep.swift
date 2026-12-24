import FolioCore
import Foundation

/// The spot one step up or down a list, for the menus that stand beside every drag.
nonisolated enum ListStep {
  static func spot<ID: Hashable & Sendable>(of id: ID, by step: Int, in ids: [ID]) -> ListSpot<ID>? {
    guard step != 0, let index = ids.firstIndex(of: id) else { return nil }
    let target = min(max(index + step, 0), ids.count - 1)
    guard target != index else { return nil }
    return step > 0 ? .after(ids[target]) : .before(ids[target])
  }

  /// What `onMove` of a list says, as a spot beside a neighbor that stays.
  static func spot<ID: Hashable & Sendable>(moving offsets: IndexSet, to destination: Int, in ids: [ID]) -> (id: ID, spot: ListSpot<ID>)? {
    guard let from = offsets.first, ids.indices.contains(from), destination != from, destination != from + 1 else { return nil }
    return destination < ids.count ? (ids[from], .before(ids[destination])) : (ids[from], .last)
  }

  /// What to show in place of one that goes: the next, or the one before the last.
  static func neighbor<ID: Equatable>(of id: ID, in ids: [ID]) -> ID? {
    guard let index = ids.firstIndex(of: id), ids.count > 1 else { return nil }
    return index + 1 < ids.count ? ids[index + 1] : ids[index - 1]
  }
}

/// The words typed into a list of choices, as a new choice: none when the list has it already.
nonisolated enum NewChoice {
  static func name(_ typed: String, among names: some Sequence<String>) -> String? {
    let name = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !name.isEmpty, !names.contains(where: { $0.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) else { return nil }
    return name
  }

  static func matches(_ name: String, _ typed: String) -> Bool {
    typed.split(whereSeparator: \.isWhitespace).allSatisfy { name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
  }
}
