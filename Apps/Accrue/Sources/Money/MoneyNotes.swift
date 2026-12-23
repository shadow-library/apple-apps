import AccrueCore
import Foundation

/// The screens' sentences that count things, with their plurals in `Money.xcstrings`.
enum MoneyNotes {
  static func daysLeft(_ days: Int) -> String {
    String(localized: "\(days) days left in the month", table: "Money")
  }
}
