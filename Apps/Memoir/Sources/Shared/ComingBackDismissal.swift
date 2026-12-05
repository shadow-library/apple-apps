import Foundation
import MemoirCore
import ShadowAppShell

/// "Not Now" on Coming back sets the choices aside for the account's day on this device only, as memoir-web keeps it in its local meta
/// (`synced-hero-provider.ts:366-375`); they come back when the day turns.
struct ComingBackDismissal {
  static let key = "\(AppIdentity.memoir.id).hero.coming-back-dismissed-on"

  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  var dismissedOn: String? { defaults.string(forKey: Self.key) }

  static func isDismissed(_ dismissedOn: String?, on day: LocalDate) -> Bool { dismissedOn == day.isoString }

  func isDismissed(on day: LocalDate) -> Bool { Self.isDismissed(dismissedOn, on: day) }

  func dismiss(on day: LocalDate) {
    defaults.set(day.isoString, forKey: Self.key)
  }
}
