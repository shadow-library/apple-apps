import AccrueCore
import ShadowStore

nonisolated enum OnboardingStanding {
  static func isNeeded<Source: RecordSource & ~Copyable>(in source: borrowing Source) throws(StoreError) -> Bool {
    guard case .absent = try AccountSettingsRecord.read(key: .accountSettings, in: source) else { return false }
    return true
  }
}
