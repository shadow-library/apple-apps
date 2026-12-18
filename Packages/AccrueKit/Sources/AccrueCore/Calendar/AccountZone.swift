import Foundation
import ShadowStore

/// The time zone the account's days are measured in: the one its settings name, else the device's.
public struct AccountZone: Sendable, Hashable {
  public static let unset = AccountZone(identifier: nil)

  public enum Source: Sendable, Hashable {
    case account(String)
    case device
    /// This device's zone data lacks the zone, so the clock is the device's.
    case unknownZone(String)
  }

  public struct Resolved: Sendable {
    public let clock: DayClock
    public let source: Source
  }

  public let identifier: String?

  public init(identifier: String?) {
    self.identifier = identifier
  }

  public init(settings: AccountSettingsRecord?) {
    self.init(identifier: settings?.timeZone)
  }

  public func resolve(device: TimeZone) -> Resolved {
    guard let identifier else { return Resolved(clock: DayClock(timeZone: device), source: .device) }
    guard let clock = DayClock(zoneIdentifier: identifier) else { return Resolved(clock: DayClock(timeZone: device), source: .unknownZone(identifier)) }
    return Resolved(clock: clock, source: .account(identifier))
  }

  public func clock(device: TimeZone) -> DayClock { resolve(device: device).clock }

  public static func load(in transaction: ReadTransaction) throws(StoreError) -> AccountZone {
    AccountZone(settings: try AccountSettingsRecord.read(key: .accountSettings, in: transaction).entry?.record)
  }

  public static func load(from store: VaultStore) async throws(StoreError) -> AccountZone {
    try await store.read { transaction in try load(in: transaction) }
  }
}
