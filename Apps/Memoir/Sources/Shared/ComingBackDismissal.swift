import Foundation
import MemoirCore
import ShadowAppShell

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
