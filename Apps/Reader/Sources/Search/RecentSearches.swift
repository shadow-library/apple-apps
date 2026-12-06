import Foundation

struct RecentSearches {
  static let key = "com.shadow.apps.reader.search.recent"
  static let limit = 10

  let defaults: UserDefaults

  func load() -> [String] {
    Array((defaults.stringArray(forKey: Self.key) ?? []).prefix(Self.limit))
  }

  @discardableResult
  func add(_ search: String) -> [String] {
    let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return load() }
    let kept = load().filter { $0.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame }
    let list = Array(([trimmed] + kept).prefix(Self.limit))
    defaults.set(list, forKey: Self.key)
    return list
  }

  func clear() {
    defaults.removeObject(forKey: Self.key)
  }
}
