import Foundation
import ShadowSync
import ShadowSyncCloudKit
import ShadowSyncRuntime
import Synchronization

/// The app's CloudKit clients and providers for its container, one of each per zone a vault can be in, made on first use and kept for the life of the process:
/// CloudKit allows one sync engine per database, which the clients share, and two providers of one zone would share its index state. Exists only in builds
/// signed with the iCloud and push capabilities.
nonisolated final class CloudKitAccess: Sendable {
  /// `running` is a client this made earlier, whose sync engine the new one shares.
  typealias ClientFactory = @Sendable (CloudKitConfiguration, _ running: (any CloudKitZoneClient)?) throws(CloudKitConfigurationError) -> any CloudKitZoneClient

  private struct Made {
    let client: any CloudKitZoneClient
    let provider: CloudKitStorageProvider
  }

  let configuration: CloudKitConfiguration
  private let zones: [CloudKitConfiguration]
  private let makeClient: ClientFactory
  private let stateStore: @Sendable (CloudKitConfiguration) -> any CloudKitStateStore
  private let made = Mutex<[String: Made]>([:])

  /// `configuration` names the zone a vault new to iCloud is kept in.
  init(
    configuration: CloudKitConfiguration, stateStore: @escaping @Sendable (CloudKitConfiguration) -> any CloudKitStateStore, makeClient: @escaping ClientFactory
  ) {
    self.configuration = configuration
    zones = configuration.vaultZones
    self.stateStore = stateStore
    self.makeClient = makeClient
  }

  static func live(configuration: CloudKitConfiguration, paths: SyncPaths) -> CloudKitAccess {
    CloudKitAccess(
      configuration: configuration,
      stateStore: { zone in CloudKitFileStateStore(fileURL: zone == configuration ? paths.cloudKitIndex : paths.cloudKitIndex(ofZone: zone.zoneName)) },
      makeClient: { zone, running throws(CloudKitConfigurationError) in
        if let running = running as? CKZoneClient { return try running.client(for: zone) }
        return try CKZoneClient(configuration: configuration, engineStateURL: paths.cloudKitEngineState).client(for: zone)
      })
  }

  var settings: SyncICloudSettings { SyncICloudSettings(configuration) }

  /// Every zone a vault can be in, in the order they are used.
  var places: [SyncICloudSettings] { zones.map { SyncICloudSettings($0) } }

  /// A location saved by a build with another container or other zones is refused rather than read from this one.
  func provider(for settings: SyncICloudSettings) throws(StorageError) -> CloudKitStorageProvider {
    guard let zone = zones.first(where: { SyncICloudSettings($0) == settings }) else {
      throw .unavailable("This build syncs with \(configuration.containerIdentifier), not with the zone \(settings.zoneName) of \(settings.containerIdentifier).")
    }
    return try resolved(zone).provider
  }

  /// The binding is a digest of the iCloud user record name, which tells one account from another.
  func account() async -> SyncAccountStatus {
    guard let client = try? running ?? resolved(configuration).client else { return .temporarilyUnavailable }
    do throws(CloudKitZoneError) {
      switch try await client.accountStatus() {
      case .available: return .available(SyncAccountBinding(kind: .iCloud, account: try await client.currentUserRecordName()))
      case .noAccount, .restricted: return .noAccount
      case .temporarilyUnavailable, .couldNotDetermine: return .temporarilyUnavailable
      }
    } catch {
      return .temporarilyUnavailable
    }
  }

  /// Asks CloudKit's sync engine to fetch, as on every foreground; does nothing before sync first needed a client.
  func refresh() async {
    guard let client = running as? CKZoneClient else { return }
    await client.refresh()
  }

  private var running: (any CloudKitZoneClient)? { made.withLock { $0.values.first?.client } }

  private func resolved(_ zone: CloudKitConfiguration) throws(StorageError) -> Made {
    let result: Result<Made, StorageError> = made.withLock { made in
      if let made = made[zone.zoneName] { return .success(made) }
      do throws(CloudKitConfigurationError) {
        let client = try makeClient(zone, made.values.first?.client)
        let fresh = Made(client: client, provider: CloudKitStorageProvider(client: client, stateStore: stateStore(zone)))
        made[zone.zoneName] = fresh
        return .success(fresh)
      } catch {
        return .failure(.unavailable(error.localizedDescription))
      }
    }
    return try result.get()
  }
}
