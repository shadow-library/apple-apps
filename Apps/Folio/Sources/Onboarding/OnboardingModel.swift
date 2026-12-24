import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// The first start of a workspace: where it is kept, then how it begins. One for each open workspace, so every window that shows it is at the same page.
///
/// Nothing is ever added beside a workspace that is on its way from a storage: the ways to begin are offered only once a whole read of the storage has ended and the
/// workspace never held anything. The answer is given last, so a stop anywhere starts again at the welcome, and what an earlier pass did is found rather than repeated:
/// the storage is connected already, and a workspace that holds something is not asked how to begin.
@MainActor
@Observable
final class OnboardingModel {
  enum Stage: Equatable {
    case welcome, storage, arriving, beginning, phrase
  }

  enum Arrival: Equatable {
    case looking, needsKey, stuck
  }

  struct Outcome: Equatable {
    let answer: OnboardingAnswer
    /// The page to show first: the starter's or one that was brought in.
    let landing: PageID?
  }

  private struct CoveredWindow {
    weak var window: FolioWindowModel?
  }

  private(set) var stage = Stage.welcome
  private(set) var arrival = Arrival.looking
  private(set) var isWorking = false
  /// Set once there is nothing left to ask.
  private(set) var outcome: Outcome?
  private(set) var failure: PresentedError?
  @ObservationIgnored private var answer = OnboardingAnswer.local
  @ObservationIgnored private var landing: PageID?
  /// The windows in which a sheet is open that brings pages in. One that was closed under its sheet counts no more.
  private var covered: [CoveredWindow] = []
  /// Which wait for the storage is on. What an earlier one was still looking at says nothing about the storage that was chosen since.
  @ObservationIgnored private var wait = 0
  /// Whether the last look found files missing although sync says it has everything there is. Each look has sync say so again, so that is no reason for the next one.
  @ObservationIgnored private var lacksFiles = false
  @ObservationIgnored private let workspace: FolioWorkspace
  @ObservationIgnored private let sync: OnboardingSync
  @ObservationIgnored private let pause: Duration

  init(workspace: FolioWorkspace, sync: OnboardingSync, pause: Duration = .seconds(10)) {
    self.workspace = workspace
    self.sync = sync
    self.pause = pause
  }

  func start() {
    if stage == .welcome { stage = .storage }
  }

  /// To where the storage was chosen, which offers to give a connected one up for another.
  func backToStorage() {
    guard stage == .beginning || stage == .arriving, !isWorking else { return }
    failure = nil
    stage = .storage
  }

  func stored(_ choice: SyncStorageChoice) async {
    guard stage == .storage, !isWorking else { return }
    switch choice {
    case .thisDevice:
      answer = .local
      await goOn()
    case .connected:
      failure = nil
      waitForTheStorage()
    }
  }

  private func waitForTheStorage() {
    answer = .synced
    arrival = .looking
    lacksFiles = false
    wait += 1
    stage = .arriving
  }

  /// While the page that waits for the storage is shown, and anew when the owner did something about what is in the way. Files that were missing in the storage come there
  /// without any news from sync, so it is looked at again now and then.
  func watch() async {
    await look()
    while stage == .arriving, (try? await Task.sleep(for: pause)) != nil {
      if arrival == .looking, failure == nil { await look() }
    }
  }

  func look() async {
    guard stage == .arriving else { return }
    let wait = wait
    let reading = await sync.look()
    let glanced = await sync.glance()
    guard wait == self.wait else { return }
    lacksFiles = reading == .looking && glanced == .settled
    await arrive(reading)
  }

  /// Whenever sync has news. What would end the waiting is looked at once more first.
  func glance() async {
    guard stage == .arriving else { return }
    let reading = await sync.glance()
    switch reading {
    case .settled where lacksFiles: return
    case .settled, .off: await look()
    case .looking: await arrive(reading)
    case .needsKey, .stuck:
      lacksFiles = false
      await arrive(reading)
    }
  }

  private func arrive(_ reading: OnboardingSync.Reading) async {
    guard stage == .arriving else { return }
    switch reading {
    case .settled: await goOn()
    case .looking: arrival = .looking
    case .needsKey: arrival = .needsKey
    case .stuck: arrival = .stuck
    // Turned off in the settings meanwhile, so where the workspace is kept is open again.
    case .off: stage = .storage
    }
  }

  /// Past the storage: to the ways to begin, or beyond them when the workspace holds something already.
  func goOn() async {
    guard stage == .storage || stage == .arriving else { return }
    await work {
      if try await BackupRestorer(workspace).isEmpty() { stage = .beginning } else { await settle() }
    }
  }

  /// Opens the workspace while its pages are still on their way. No phrase is offered, since the one made on another device may not have arrived either.
  func openNow() {
    guard stage == .arriving else { return }
    finish()
  }

  func addStarterPages() async {
    guard await mayAdd() else { return }
    await begin {
      landing = try await StarterContent.add(to: workspace)
      await settle()
    }
  }

  /// Asked before anything is added or brought in. A storage may have been connected in the settings meanwhile; what it holds is waited for then.
  func mayAdd() async -> Bool {
    guard stage == .beginning, !isWorking else { return false }
    isWorking = true
    let reading = await sync.look()
    isWorking = false
    guard stage == .beginning else { return false }
    guard reading != .settled, reading != .off else { return true }
    waitForTheStorage()
    return false
  }

  func beginEmpty() async { await begin { await settle() } }

  /// A backup was restored; it may have held no page at all.
  func restored() async { await begin { await settle() } }

  /// Going on ends the first start in every window, and with it whatever sheet one of them shows.
  var isCovered: Bool { covered.contains { $0.window != nil } }

  func cover(_ window: FolioWindowModel, _ isCovered: Bool) {
    covered.removeAll { $0.window == nil || $0.window === window }
    if isCovered { covered.append(CoveredWindow(window: window)) }
  }

  /// The import's sheet closed, or pages came from the storage while the owner was choosing. Nothing is left to choose once there are pages.
  func pagesMayHaveCome() async {
    guard !isCovered else { return }
    await begin {
      let pages = try await workspace.read { try $0.pages(in: .workspace).contains { $0.trashedAt == nil } }
      if pages { await settle() }
    }
  }

  func land(on page: PageID) { landing = page }

  func phraseClosed() async {
    guard stage == .phrase, await !sync.lacksPhrase() else { return }
    finish()
  }

  func skipPhrase() {
    if stage == .phrase { finish() }
  }

  private func begin(_ choice: () async throws -> Void) async {
    guard stage == .beginning else { return }
    await work(choice)
  }

  private func work(_ body: () async throws -> Void) async {
    guard !isWorking else { return }
    isWorking = true
    defer { isWorking = false }
    failure = nil
    do {
      try await body()
    } catch {
      failure = FolioErrors.presented(error)
    }
  }

  private func settle() async {
    if answer == .synced, await sync.lacksPhrase() { stage = .phrase } else { finish() }
  }

  private func finish() {
    if outcome == nil { outcome = Outcome(answer: answer, landing: landing) }
  }
}
