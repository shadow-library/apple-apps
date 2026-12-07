import Foundation
import MemoirCore
import ShadowStore

nonisolated enum OnboardingStanding {
  static func isNeeded<Source: RecordSource & ~Copyable>(in source: borrowing Source) throws(StoreError) -> Bool {
    guard case .absent = try AccountSettingsRecord.read(key: .accountSettings, in: source) else { return false }
    let commands = try MemoirCommand.listing(in: source)
    return commands.entries.isEmpty && commands.unreadable == 0
  }
}
