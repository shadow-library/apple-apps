import FolioCore
import Foundation

/// The view of each database last shown on this device, for the latest few hundred databases.
nonisolated struct ViewMemory {
  static let key = "com.shadow.apps.folio.database.views"
  static let capacity = 300

  let defaults: UserDefaults

  init(_ defaults: UserDefaults) {
    self.defaults = defaults
  }

  func view(of database: PageID) -> ViewID? { entries.last { $0.first == database.text }.flatMap { $0.last }.flatMap { ViewID($0) } }

  func remember(_ view: ViewID, of database: PageID) {
    let kept = entries.filter { $0.first != database.text } + [[database.text, view.text]]
    defaults.set(Array(kept.suffix(Self.capacity)), forKey: Self.key)
  }

  private var entries: [[String]] { defaults.array(forKey: Self.key) as? [[String]] ?? [] }
}
