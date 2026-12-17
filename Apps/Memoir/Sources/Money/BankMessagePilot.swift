import Foundation

enum BankMessagePilot {
  static let preference = "\(MemoirDeviceDefaults.prefix)money.import-bank-messages"

  static func isEnabled(in context: MemoirScreenContext) -> Bool {
    #if os(iOS) && SHADOW_MEMOIR_BANK_MESSAGES
      !context.isDemo && context.defaults.bool(forKey: preference)
    #else
      false
    #endif
  }
}
