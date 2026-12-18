import Foundation

enum BankMessagePilot {
  static let preference = "\(AccrueDeviceDefaults.prefix)money.import-bank-messages"

  static func isEnabled(in context: AccrueScreenContext) -> Bool {
    #if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
      !context.isDemo && context.defaults.bool(forKey: preference)
    #else
      false
    #endif
  }
}
