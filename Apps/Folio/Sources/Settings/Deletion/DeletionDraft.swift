import Foundation

/// What the owner has agreed to and typed so far. Nothing is deleted before all of it is there.
nonisolated struct DeletionDraft: Equatable {
  enum Statement: String, CaseIterable {
    case gone, others
  }

  private(set) var agreed: Set<Statement> = []
  var typed = ""

  static var word: String { String(localized: "Delete", table: "Settings").localizedUppercase }

  mutating func set(_ statement: Statement, _ isAgreed: Bool) {
    if isAgreed { agreed.insert(statement) } else { agreed.remove(statement) }
  }

  func isComplete(word: String = Self.word) -> Bool {
    agreed.count == Statement.allCases.count && typed.trimmingCharacters(in: .whitespacesAndNewlines).compare(word, options: .caseInsensitive) == .orderedSame
  }
}
