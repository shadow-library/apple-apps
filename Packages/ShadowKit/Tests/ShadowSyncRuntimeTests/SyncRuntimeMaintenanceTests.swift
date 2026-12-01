import Foundation
import ShadowSync
import ShadowTestSupport
import Testing

@testable import ShadowSyncRuntime

@Suite("SyncRuntime maintenance", TestTimeLimit.standard)
struct SyncRuntimeMaintenanceTests {
  private static let compactsEveryTime = SyncConfiguration(compactionAge: .zero, compactionFiles: 1, compactionInterval: .zero)

  private static func started(_ provider: ControlledProvider) async throws -> RuntimeHarness {
    let harness = try RuntimeHarness(InMemoryKeychain().device("phone"), provider: provider, configuration: compactsEveryTime)
    await harness.runtime.start()
    await harness.runtime.foreground()
    try await harness.write("n1")
    await harness.advance(by: .seconds(2))
    return harness
  }

  private static func returnLater(_ harness: RuntimeHarness) async {
    await harness.advance(by: SyncSchedulePolicy().maintenanceInterval)
    await harness.runtime.foreground()
  }

  @Test("should clear full storage that maintenance met once maintenance goes through, though nothing waits to upload")
  func shouldClearFullStorageOnceMaintenanceGoesThrough() async throws {
    let provider = ControlledProvider()
    let harness = try await Self.started(provider)
    defer { Task { await harness.runtime.shutdown() } }
    #expect(try await !harness.hasPendingChanges())

    provider.failPuts(with: .quotaExceeded)
    await Self.returnLater(harness)
    #expect(harness.runtime.status == .attentionNeeded(.quotaFull))

    provider.failPuts(with: nil)
    await Self.returnLater(harness)

    #expect(try await !harness.hasPendingChanges())
    #expect(harness.runtime.status == .upToDate)
  }

  @Test("should keep full storage from maintenance after a run with nothing to upload, and clear it once an upload goes through")
  func shouldClearMaintenanceFullStorageOnceAnUploadGoesThrough() async throws {
    let provider = ControlledProvider()
    let harness = try await Self.started(provider)
    defer { Task { await harness.runtime.shutdown() } }

    provider.failPuts(with: .quotaExceeded)
    await Self.returnLater(harness)
    provider.failPuts(with: nil)
    await harness.advance(by: .seconds(45))
    #expect(harness.runtime.status == .attentionNeeded(.quotaFull))

    try await harness.write("n2")
    await harness.advance(by: .seconds(2))

    #expect(try await !harness.hasPendingChanges())
    #expect(harness.runtime.status == .upToDate)
  }

  @Test("should report refused deletes as their own state, keep uploading, and clear once collection goes through")
  func shouldReportRefusedDeletesAndKeepUploading() async throws {
    let provider = ControlledProvider()
    let harness = try await Self.started(provider)
    defer { Task { await harness.runtime.shutdown() } }

    provider.fail(.delete, with: .deleteRefused)
    await Self.returnLater(harness)

    #expect(harness.runtime.status == .attentionNeeded(.deleteRefused))
    #expect(SyncAttentionReason.deleteRefused.stops == .nothing)
    #expect(await harness.runtime.currentPhase?.canSync == true)
    #expect(await harness.runtime.runRecord.failedRuns == 0)

    try await harness.write("n2")
    await harness.advance(by: .seconds(2))
    #expect(try await !harness.hasPendingChanges())
    #expect(harness.runtime.status == .attentionNeeded(.deleteRefused))

    await Self.returnLater(harness)
    #expect(harness.runtime.status == .upToDate)
  }

  @Test("should try refused deletes again on the next catch-up, without waiting for the maintenance interval")
  func shouldRetryRefusedDeletesOnTheNextCatchUp() async throws {
    let provider = ControlledProvider()
    let harness = try await Self.started(provider)
    defer { Task { await harness.runtime.shutdown() } }
    provider.fail(.delete, with: .deleteRefused, times: 2)
    await Self.returnLater(harness)
    #expect(harness.runtime.status == .attentionNeeded(.deleteRefused))

    await harness.advance(by: .seconds(45))
    #expect(harness.runtime.status == .attentionNeeded(.deleteRefused))
    await harness.runtime.foreground()
    #expect(harness.runtime.status == .attentionNeeded(.deleteRefused))

    await harness.runtime.foreground()
    #expect(harness.runtime.status == .upToDate)
  }
}
