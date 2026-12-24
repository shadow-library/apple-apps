import FolioCore
import Foundation

/// The block each page was last left at on this device, for the pages left last.
nonisolated struct PagePlaces: Equatable {
  static let kept = 100
  private static let key = "com.shadow.apps.folio.page.places"
  private static let separator: Character = "/"

  /// The page left last at the end.
  private(set) var entries: [String] = []

  init() {}

  init(in defaults: UserDefaults) {
    entries = defaults.stringArray(forKey: Self.key) ?? []
  }

  func save(in defaults: UserDefaults) { defaults.set(entries, forKey: Self.key) }

  func block(on page: PageID) -> BlockID? {
    guard let entry = entries.last(where: { Self.isAbout(page, $0) }) else { return nil }
    return entry.split(separator: Self.separator).last.flatMap { BlockID(String($0)) }
  }

  /// Nil for a page left at its top.
  mutating func leave(_ page: PageID, at block: BlockID?) {
    entries.removeAll { Self.isAbout(page, $0) }
    if let block { entries.append("\(page.text)\(Self.separator)\(block.text)") }
    entries.removeFirst(max(entries.count - Self.kept, 0))
  }

  private static func isAbout(_ page: PageID, _ entry: String) -> Bool { entry.hasPrefix("\(page.text)\(separator)") }
}
