import AccrueCore
import Foundation
import OSLog
import Observation
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowJobs
import ShadowStore

/// What the Ask screen and the foreground hook run insights through: the vault's one `InsightEngine` (one runner per vault keeps a second attempt of a
/// job from starting on this device), its router, whether a standard call has somewhere to go (`AIServices.isReadyForStandardCalls`), and the settler that prices calls
/// left pending (a cancelled call, or an OpenRouter figure that had not arrived), which otherwise stay out of the spend and its caps.
nonisolated struct InsightAccess: Sendable {
  let engine: InsightEngine
  let router: InsightEngine.RouterSource
  let isProviderReady: @Sendable () async -> Bool
  let leases: LeaseClock
  let settler: CostSettler?

  /// Prices what the attempt left pending once it ends.
  func settle(after handle: AttemptHandle) async {
    _ = await handle.result
    await settler?.settle()
  }
}

/// Owns the open vault's insight engine and its cost settler for the life of the process. Insights start only while the app is in the foreground: the
/// first time a vault is in the foreground the engine resumes this device's interrupted attempts, and at every return to the foreground the standing
/// question's due night runs, on whichever device is open.
@MainActor
@Observable
final class AccrueInsights {
  nonisolated private static var logger: Logger { Logger(subsystem: AppIdentity.accrue.id, category: "insights") }

  private let makeAccess: (AccrueOpenedVault) -> InsightAccess
  private var vault: AccrueOpenedVault?
  private(set) var access: InsightAccess?
  private var foregroundRun: Task<Void, Never>?
  private var resumed = false
  private(set) var isActive = false

  convenience init(ai: AIServices, trustedClock: TrustedClock?) {
    self.init { opened in Self.access(store: opened.store, clock: opened.clock, ai: ai, trustedClock: trustedClock) }
  }

  init(makeAccess: @escaping (AccrueOpenedVault) -> InsightAccess) {
    self.makeAccess = makeAccess
  }

  /// The engine of the vault whose store `context` holds; nil when the screen's vault is not the one followed.
  func access(for context: AccrueScreenContext) -> InsightAccess? {
    guard let vault, vault.store === context.store else { return nil }
    return access
  }

  /// Builds the engine for a newly opened vault, and runs it at once when the app is in the foreground; keeps following a vault already followed.
  func follow(_ opened: AccrueOpenedVault?) async {
    guard let opened else {
      access?.settler?.shutDown()
      vault = nil
      access = nil
      return
    }
    if let vault, vault.store === opened.store { return }
    access?.settler?.shutDown()
    vault = opened
    resumed = false
    let made = makeAccess(opened)
    access = made
    made.settler?.settleLeftovers()
    await foreground()
  }

  /// Insights run only in the foreground: a launch or a wake for a push in the background builds the engine and runs nothing.
  func phaseChanged(isActive: Bool) async {
    self.isActive = isActive
    await foreground()
  }

  /// Resumes this device's interrupted attempts once per vault, then runs the standing question's due night; a run already under way is not asked again.
  private func foreground() async {
    guard isActive, let vault, let access, foregroundRun == nil else { return }
    let resume = !resumed
    resumed = true
    let task = Task { await Self.runForeground(access: access, vault: vault, resume: resume) }
    foregroundRun = task
    await task.value
    foregroundRun = nil
  }

  static func access(store: VaultStore, clock: AccrueClock, ai: AIServices, trustedClock: TrustedClock?) -> InsightAccess {
    let leases = LeaseClock(trusted: trustedClock, device: clock.now)
    let router: InsightEngine.RouterSource = { await ai.router(store: store) }
    let engine = InsightEngine(store: store, router: router, clock: leases)
    return InsightAccess(engine: engine, router: router, isProviderReady: { await ai.isReadyForStandardCalls }, leases: leases, settler: ai.settler(for: store))
  }

  /// Waits for what it started, then prices the calls those attempts left pending.
  nonisolated static func runForeground(access: InsightAccess, vault: AccrueOpenedVault, resume: Bool) async {
    var started: [AttemptHandle] = []
    if resume {
      do {
        started = try await access.engine.resumeInterrupted()
      } catch {
        logger.error("Interrupted insights could not be resumed code=\(error.code, privacy: .public)")
      }
    }
    do {
      if await access.isProviderReady() {
        let zone = try await AccountZone.load(from: vault.store)
        let local = try vault.clock.localNow(in: zone)
        if case .started(let handle) = try await access.engine.runDue(at: local) { started.append(handle) }
      }
    } catch {
      logger.error("The standing question could not run code=\(error.code, privacy: .public)")
    }
    for handle in started { _ = await handle.result }
    await access.settler?.settle()
  }
}

extension AccrueClock {
  /// The account's date and minute now, in the clock in force, as `runDue` and a schedule's `setAt` take them.
  nonisolated func localNow(in zone: AccountZone) throws(CalendarError) -> ZonedFields {
    try zone.clock(device: deviceZone()).zonedFields(at: Self.millis(now()))
  }
}

extension Error {
  nonisolated fileprivate var code: String { (self as? any ShadowError)?.code ?? "unknown" }
}
