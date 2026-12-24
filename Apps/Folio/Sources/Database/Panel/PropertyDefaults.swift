import FolioCore
import Foundation

/// What a new property or database starts with where the core leaves it to the app.
nonisolated enum DatabaseDefaults {
  static var statuses: [OptionDraft] {
    OptionDraft.statuses(
      todo: String(localized: "To do", table: "Database"), active: String(localized: "In progress", table: "Database"), done: String(localized: "Done", table: "Database"))
  }

  static var number: PropertyConfig {
    var config = PropertyConfig()
    config.numberStyle = .grouped
    return config
  }
}

nonisolated enum Currencies {
  /// The currency of the device's region.
  static var own: String { Locale.autoupdatingCurrent.currency?.identifier ?? "USD" }

  static func name(_ code: String) -> String { Locale.autoupdatingCurrent.localizedString(forCurrencyCode: code) ?? code }

  /// By code and by name; the owner's own and the common ones come first while nothing is typed.
  static func matching(_ typed: String) -> [String] {
    let first = [own, "USD", "EUR", "GBP", "JPY", "CHF", "CNY", "INR"]
    let known = Locale.commonISOCurrencyCodes
    let ordered = first.enumerated().filter { first.firstIndex(of: $1) == $0 }.map(\.element) + known.filter { !first.contains($0) }.sorted { name($0) < name($1) }
    return typed.isEmpty ? ordered : ordered.filter { NewChoice.matches("\($0) \(name($0))", typed) }
  }
}
