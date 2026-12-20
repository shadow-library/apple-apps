import AccrueCore
import ShadowStore

/// The vault's settings record as Settings finds it: absent until onboarding, or the first choice made here, creates it.
nonisolated enum SettingsSnapshot: Sendable, Equatable {
  case unset
  case set(AccountSettingsRecord)
  case unreadable

  var record: AccountSettingsRecord? {
    guard case .set(let record) = self else { return nil }
    return record
  }

  static func load(in transaction: ReadTransaction) throws(StoreError) -> SettingsSnapshot {
    switch try AccountSettingsRecord.read(key: .accountSettings, in: transaction) {
    case .absent: .unset
    case .readable(let entry): .set(entry.record)
    case .unreadable: .unreadable
    }
  }
}
