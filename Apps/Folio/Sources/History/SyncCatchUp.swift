import ShadowAppShell
import ShadowSync
import ShadowSyncRuntime

extension SyncRuntimes {
  /// Looks for what other devices changed and returns whether this device has all of it now. A workspace no storage is attached to has nothing to wait for.
  func catchUp() async -> Bool {
    guard !isInert else { return true }
    guard hasStarted, let runtime else { return false }
    let before = await runtime.runRecord.runs
    await runtime.changeNotice()
    let record = await runtime.runRecord
    return await Self.isCaughtUp(runtime.currentPhase, runtime.status, ranThrough: record.runs > before && record.consecutiveFailures == 0)
  }

  nonisolated static func isCaughtUp(_ phase: SyncPhase?, _ status: SyncStatus, ranThrough: Bool) -> Bool {
    switch (phase, status) {
    case (.detached, _): true
    case (.vault(.ready), .upToDate), (.vault(.ready), .syncing): ranThrough
    // Only the worst problem is told, so one that keeps uploads back may hide another that keeps downloads back.
    case (.vault(.ready), .attentionNeeded(let reason)): ranThrough && reason.stops == .nothing
    default: false
    }
  }
}
