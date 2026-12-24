import FolioCore
import Foundation

/// The emoji and symbols chosen last on this device. Pictures are not among them: each belongs to the page it was added for.
nonisolated struct RecentIcons: Equatable {
  private(set) var icons: [PageIcon]

  init(in defaults: UserDefaults) {
    icons = (defaults.stringArray(forKey: Self.key) ?? []).compactMap(Self.icon)
  }

  mutating func note(_ icon: PageIcon, in defaults: UserDefaults) {
    guard Self.text(icon) != nil else { return }
    icons = Array(([icon] + icons.filter { $0 != icon }).prefix(Self.count))
    defaults.set(icons.compactMap(Self.text), forKey: Self.key)
  }

  private static func text(_ icon: PageIcon) -> String? {
    switch icon {
    case .emoji(let text): "emoji/\(text)"
    case .symbol(let name, let color): "symbol/\(name)/\(color?.rawValue ?? "")"
    case .image, .unsupported: nil
    }
  }

  private static func icon(_ text: String) -> PageIcon? {
    let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    switch parts.first {
    case "emoji" where parts.count == 2 && !parts[1].isEmpty: return .emoji(parts[1])
    case "symbol" where parts.count == 3 && !parts[1].isEmpty: return .symbol(parts[1], FolioColor(rawValue: parts[2]))
    default: return nil
    }
  }

  private static let key = "com.shadow.apps.folio.icons.recent"
  private static let count = 24
}
