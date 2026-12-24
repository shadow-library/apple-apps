import CloudKit
import Foundation
import ShadowSync
import Testing

@testable import ShadowSyncCloudKit

@Suite("CKZoneClient", TestTimeLimit.quick)
struct CKZoneClientTests {
  private static let zone = CKRecordZone.ID(zoneName: "vault-default", ownerName: CKCurrentUserDefaultName)

  @Test("should fail a feed page when a record failed to arrive, rather than move the token past it")
  func failsPagesWithMissingRecords() {
    let good = CKRecord.ID(recordName: "o-1", zoneID: Self.zone)
    let broken = CKRecord.ID(recordName: "o-2", zoneID: Self.zone)
    let page: [CKRecord.ID: Result<CKRecord, any Error>] = [
      good: .success(CKRecord(recordType: CloudKitRecordLayout.recordType, recordID: good)), broken: .failure(CKError(.serverRejectedRequest)),
    ]
    #expect(throws: CloudKitZoneError.storage(.underlying("CloudKit refused the request (error 15)."))) { try CKZoneConnection.feedChanges(page) }
  }

  @Test("should skip records of another type and report a vault record without its fields as deleted")
  func readsFeedPages() throws {
    let foreign = CKRecord.ID(recordName: "x-1", zoneID: Self.zone)
    let hollow = CKRecord.ID(recordName: "o-3", zoneID: Self.zone)
    let page: [CKRecord.ID: Result<CKRecord, any Error>] = [
      foreign: .success(CKRecord(recordType: "Other", recordID: foreign)), hollow: .success(CKRecord(recordType: CloudKitRecordLayout.recordType, recordID: hollow)),
    ]
    let changes = try CKZoneConnection.feedChanges(page)
    #expect(changes.changed.isEmpty)
    #expect(changes.deleted == [CloudKitRecordName("o-3")])
  }

  @Test("should allow one live client per container in a process")
  func claimsOneEnginePerContainer() {
    var first = CloudKitEngineClaim.claim("iCloud.com.shadow.apps.claim-test")
    #expect(first?.container == "iCloud.com.shadow.apps.claim-test")
    #expect(CloudKitEngineClaim.claim("iCloud.com.shadow.apps.claim-test") == nil)
    #expect(CloudKitEngineClaim.claim("iCloud.com.shadow.apps.claim-other") != nil)
    first = nil
    #expect(CloudKitEngineClaim.claim("iCloud.com.shadow.apps.claim-test") != nil)
  }

  @Test("should tell each zone of the container only of its own changes and deletion, and every zone once a fetch is over")
  func shouldPassOnEachZonesEvents() async throws {
    let other = CKRecordZone.ID(zoneName: "vault-default-2", ownerName: CKCurrentUserDefaultName)
    let state = FileManager.default.temporaryDirectory.appending(path: "CKZoneClientTests-\(UUID().uuidString).json")
    let bridge = CKSyncEngineBridge(zoneIDs: [Self.zone, other], stateURL: state)
    var first = bridge.events(of: Self.zone).makeAsyncIterator()
    var second = bridge.events(of: other).makeAsyncIterator()

    bridge.noteFetchStarted()
    bridge.noteDeletion(of: other, .purged)
    bridge.noteChanges(in: [Self.zone, CKRecordZone.ID(zoneName: "unrelated", ownerName: CKCurrentUserDefaultName)])
    bridge.noteFetchFinished()
    bridge.noteDeletion(of: Self.zone, .missing)

    #expect(await first.next() == .remoteChange)
    #expect(await first.next() == .zoneDeleted(.missing))
    #expect(await second.next() == .zoneDeleted(.purged))
    #expect(await second.next() == .remoteChange)
  }
}
