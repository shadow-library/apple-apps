import FolioCore
import Foundation
import Observation

/// What was looked for lately, kept on this device only and never synced.
@MainActor
@Observable
final class RecentSearches {
  nonisolated static let key = "com.shadow.apps.folio.search.recent"
  nonisolated static let limit = 10

  private(set) var texts: [String]
  @ObservationIgnored private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
    texts = defaults.stringArray(forKey: Self.key) ?? []
  }

  /// Another window may have searched since.
  func refresh() {
    let stored = defaults.stringArray(forKey: Self.key) ?? []
    if stored != texts { texts = stored }
  }

  func remember(_ text: String) {
    refresh()
    save(Self.adding(text, to: texts))
  }

  func forget(_ text: String) {
    refresh()
    save(texts.filter { $0 != text })
  }

  func clear() { save([]) }

  private func save(_ texts: [String]) {
    self.texts = texts
    if texts.isEmpty { defaults.removeObject(forKey: Self.key) } else { defaults.set(texts, forKey: Self.key) }
  }

  /// The newest first; one looked for again in other letters takes the place of the earlier one. Of a long text pasted by mistake only what a search reads is kept.
  nonisolated static func adding(_ text: String, to texts: [String]) -> [String] {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(SearchQuery.maximumLength).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return texts }
    return Array(([text] + texts.filter { $0.compare(text, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame }).prefix(limit))
  }
}
