import AccrueCore
import Foundation
import OSLog
import ShadowAppShell
import ShadowCore
import ShadowStore

/// Closes the owner's ended budget periods into savings, for the owner's vault only and only while the app is in the foreground: when the vault opens, on
/// every return to the foreground and when the account's day turns, which is before any budget edit can be offered for the new day. Each closable period
/// closes oldest first in a write of its own (`BudgetCloses.close`, which judges it again as the write reads the vault). Runs are serial: a request
/// during a run makes one more after it, and a run stops before its next write once the app leaves the foreground, leaving the rest to the next. A
/// close another device made first and a period that no longer closes end quietly; a failure is only logged, by its code. Following the day that ends,
/// as when a read fails, starts again at the next request.
@MainActor
final class BudgetPeriodCloser {
  typealias Triggers = @MainActor (AccrueOpenedVault) -> AsyncThrowingStream<AccrueToday, any Error>

  nonisolated private static var logger: Logger { Logger(subsystem: AppIdentity.accrue.id, category: "budget-closes") }

  private let triggers: Triggers
  private var opened: AccrueOpenedVault?
  private var isActive = false
  private var following: Task<Void, Never>?
  private var subscription = 0
  private var running: Task<Void, Never>?
  private var runsAgain = false
  /// Runs started since the closer was made.
  private(set) var runs = 0

  init(triggers: @escaping Triggers = { AccrueScreenContext($0).observeToday() }) {
    self.triggers = triggers
  }

  /// Whether the account's day is being followed.
  var isFollowingDays: Bool { following != nil }

  func follow(_ opened: AccrueOpenedVault?) {
    let owner = opened.flatMap { $0.isDemo ? nil : $0 }
    if let owner, let current = self.opened, current.store === owner.store { return }
    following?.cancel()
    following = nil
    self.opened = owner
    subscribe()
  }

  @discardableResult
  func phaseChanged(isActive: Bool) -> Task<Void, Never>? {
    let becameActive = isActive && !self.isActive
    self.isActive = isActive
    return becameActive ? request() : nil
  }

  private func subscribe() {
    guard following == nil, let opened else { return }
    subscription += 1
    let current = subscription
    let triggers = triggers(opened)
    following = Task { [weak self] in
      do {
        for try await _ in triggers {
          guard let self, !Task.isCancelled else { return }
          self.request()
        }
      } catch {
        guard !Task.isCancelled else { return }
        Self.logger.error("Budget closes stopped following the day code=\(error.code, privacy: .public)")
      }
      guard let self, !Task.isCancelled, self.subscription == current else { return }
      self.following = nil
    }
  }

  /// Follows nothing and waits for a run under way, as before the vault's files go.
  func stop() async {
    let run = running
    follow(nil)
    await run?.value
  }

  /// One run at a time; a request made while one runs runs once more after it, against the vault followed then. A run for a vault no longer followed
  /// stops after the write under way.
  @discardableResult
  func request() -> Task<Void, Never>? {
    guard opened != nil, isActive else { return nil }
    subscribe()
    if let running {
      runsAgain = true
      return running
    }
    let task = Task {
      repeat {
        runsAgain = false
        if let opened, isActive {
          runs += 1
          await run(opened)
        }
      } while runsAgain
      running = nil
    }
    running = task
    return task
  }

  /// Whether a run for `opened` may write on: the vault is still followed and the app still in the foreground.
  private func goesOn(_ opened: AccrueOpenedVault) -> Bool {
    isActive && self.opened?.store === opened.store
  }

  private func run(_ opened: AccrueOpenedVault) async {
    let writer = AccrueScreenContext(opened).writer
    do {
      let today = try await AccrueScreenContext(opened).today().date
      let moment = EditMoment(instantMillis: AccrueClock.millis(opened.clock.now()), today: today)
      var closed = 0
      for period in try await opened.store.read({ transaction in try BudgetCloseReads.closable(in: transaction, at: moment) }) {
        guard goesOn(opened) else { return }
        guard case .closed = try await writer.write({ _, transaction in try BudgetCloses.close(period, in: &transaction) }) else { continue }
        closed += 1
      }
      if closed > 0 { Self.logger.notice("Budget periods closed count=\(closed)") }
    } catch {
      Self.logger.error("Budget periods could not be closed code=\(error.code, privacy: .public)")
    }
  }
}

extension Error {
  nonisolated fileprivate var code: String { (self as? any ShadowError)?.code ?? "unknown" }
}
