import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowSyncRuntime
import ShadowTestSupport
import SwiftUI
import Testing

@testable import ShadowAppShell

/// `BGTaskScheduler` as a test drives it: what was asked for and taken back, in order, and the start of a refresh.
@MainActor
private final class FakeRefreshScheduler: BackgroundRefreshScheduler {
  enum Call: Equatable {
    case submit
    case cancel
  }

  private(set) var registered: [String] = []
  private(set) var calls: [Call] = []
  private(set) var earliest: Date?
  var refusal: BackgroundRefreshRefusal?
  /// What answering a request takes.
  var answering: @MainActor () async -> Void = {}
  private var launch: (@MainActor (any BackgroundRefreshTask) -> Void)?

  func register(_ identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) {
    registered.append(identifier)
    self.launch = launch
  }

  func submit(_ identifier: String, notBefore date: Date) async throws(BackgroundRefreshRefusal) {
    calls.append(.submit)
    earliest = date
    await answering()
    if let refusal { throw refusal }
  }

  func cancel(_ identifier: String) { calls.append(.cancel) }

  func start() -> FakeRefreshTask {
    let task = FakeRefreshTask()
    launch?(task)
    return task
  }
}

@MainActor
private final class FakeRefreshTask: BackgroundRefreshTask {
  private(set) var completions: [Bool] = []
  private var expiration: (@MainActor () -> Void)?

  func onExpiration(_ handler: @escaping @MainActor () -> Void) { expiration = handler }
  func complete(success: Bool) { completions.append(success) }
  func expire() { expiration?() }
}

/// Holds a step of a refresh until the test lets it go on.
@MainActor
private final class Gate {
  private(set) var isReached = false
  private var waiting: CheckedContinuation<Void, Never>?

  func hold() async {
    isReached = true
    await withCheckedContinuation { waiting = $0 }
  }

  func open() {
    waiting?.resume()
    waiting = nil
  }
}

@MainActor
@Suite("Sync background refresh", TestTimeLimit.standard)
struct SyncBackgroundRefreshTests {
  private static let identifier = "com.shadow.apps.shelltest.refresh"

  /// A device that synced a folder and has just gone to the background, and what a refresh of it did.
  @MainActor
  private final class Device {
    let world: SyncWorld
    let runtimes: SyncRuntimes
    let scheduler = FakeRefreshScheduler()
    let store: VaultStore
    let runtime: SyncRuntime
    var opened = 0
    var settle: @MainActor () async -> Void = {}

    init(deadline: Duration = .seconds(25), policy: SyncSchedulePolicy = .init()) async throws {
      world = try SyncWorld()
      runtimes = world.runtimes(policy: policy)
      let clock: TrustedClock
      (store, clock) = try SyncWorld.openStore()
      await runtimes.phaseChanged(.active)
      await runtimes.launch(store, trustedClock: clock)
      runtime = try #require(runtimes.runtime)
      runtimes.refreshInBackground(
        SyncBackgroundRefreshTests.identifier, through: scheduler, deadline: deadline, opening: { [unowned self] in opened += 1 }, settling: { [unowned self] in await settle() })
    }

    func attach() async throws {
      #expect(try await runtime.attach(world.settings, choice: .create).canSync)
      try await SyncWorld.until("the attached vault is up to date") { self.runtimes.status == .upToDate }
      await runtime.changeNotice()
      try await SyncWorld.until("the runs that attaching asked for are done") { self.runtimes.status == .upToDate }
    }

    func leave() async throws {
      try await attach()
      await runtimes.phaseChanged(.background)
    }

    func close() async {
      await runtimes.shutDown()
      world.remove()
    }
  }

  private static func ended(_ task: FakeRefreshTask) async throws {
    try await SyncWorld.until("the refresh ends") { !task.completions.isEmpty }
  }

  @Test func shouldAskForARefreshOnlyWhileAVaultSyncsAsTheAppLeaves() async throws {
    let device = try await Device()
    #expect(device.scheduler.registered == [Self.identifier] && device.runtimes.refreshesInBackground)
    #expect(device.scheduler.calls.isEmpty, "nothing is asked for while the app is in front")

    await device.runtimes.phaseChanged(.background)
    #expect(device.scheduler.calls == [.cancel], "nothing syncs, so nothing earlier may stand")

    await device.runtimes.phaseChanged(.active)
    try await device.leave()
    #expect(device.scheduler.calls == [.cancel, .submit])
    let earliest = try #require(device.scheduler.earliest)
    #expect(earliest.timeIntervalSinceNow > SyncBackgroundRefresh.interval - 60)
    await device.close()
  }

  @Test func shouldGoOnWithoutARefreshTheSystemRefuses() async throws {
    let device = try await Device()
    device.scheduler.refusal = .unavailable
    try await SyncWorld.writeNote("Ashfall", in: device.store)
    try await device.leave()
    #expect(device.scheduler.calls == [.submit])
    #expect(try await SyncWorld.isUploaded(device.store))
    await device.close()
  }

  @Test func shouldDownloadSettleAndUploadInOnePassAndAskForTheNextOne() async throws {
    let device = try await Device(policy: SyncSchedulePolicy(uploadDelay: .seconds(60), pollInterval: .milliseconds(100)))
    try await device.leave()
    let before = device.world.provider.listings
    var listedAtSettling = 0
    device.settle = {
      listedAtSettling = device.world.provider.listings
      try? await SyncWorld.writeNote("Put back", in: device.store)
    }

    let task = device.scheduler.start()
    try await Self.ended(task)

    #expect(task.completions == [true] && device.opened == 1)
    #expect(device.scheduler.calls == [.submit, .submit], "the next one is asked for by the one that runs")
    #expect(listedAtSettling > before, "what arrived is there when the app settles it")
    #expect(try await SyncWorld.isUploaded(device.store), "what settling wrote does not wait for the delay of an open app")
    let listed = device.world.provider.listings
    try await Task.sleep(for: .milliseconds(400))
    #expect(device.world.provider.listings == listed, "no timer goes on in the background")
    task.expire()
    try await Task.sleep(for: .milliseconds(50))
    #expect(task.completions == [true], "a task is completed once")
    await device.close()
  }

  /// The app as the system starts it for a refresh: the vault synced before, and only the refresh opens it.
  private static func startedByTheSystem(policy: SyncSchedulePolicy = .init(), settling: @escaping @MainActor (SyncRuntimes) async -> Void = { _ in }) async throws
    -> (world: SyncWorld, runtimes: SyncRuntimes, scheduler: FakeRefreshScheduler)
  {
    let earlier = try await Device()
    try await earlier.leave()
    await earlier.runtimes.shutDown()
    let (world, store) = (earlier.world, earlier.store)
    let runtimes = world.runtimes(policy: policy)
    let scheduler = FakeRefreshScheduler()
    runtimes.refreshInBackground(
      identifier, through: scheduler, opening: { await runtimes.launch(store, trustedClock: TrustedClock()) }, settling: { await settling(runtimes) })
    return (world, runtimes, scheduler)
  }

  @Test func shouldLookOnlyOnceWhenTheRefreshOpensTheVaultItself() async throws {
    var runs: [Int] = []
    let (world, runtimes, scheduler) = try await Self.startedByTheSystem { runtimes in
      if let runtime = runtimes.runtime { runs.append(await runtime.runRecord.runs) }
    }

    let task = scheduler.start()
    try await Self.ended(task)

    #expect(task.completions == [true] && runs == [1])
    #expect(scheduler.calls == [.submit, .submit], "asked for by the refresh, and again once the launch found a storage")
    await runtimes.shutDown()
    world.remove()
  }

  @Test func shouldLeaveAVaultItOpenedItselfInTheBackground() async throws {
    let (world, runtimes, scheduler) = try await Self.startedByTheSystem(policy: SyncSchedulePolicy(pollInterval: .milliseconds(100)))

    let task = scheduler.start()
    try await Self.ended(task)

    let listed = world.provider.listings
    try await Task.sleep(for: .milliseconds(400))
    #expect(world.provider.listings == listed, "no timer goes on in the background")
    await runtimes.shutDown()
    world.remove()
  }

  @Test(arguments: [true, false])
  func shouldEndInTimeAndLeaveTheRuntimesInTheBackground(isTakenBack: Bool) async throws {
    let device = try await Device(deadline: isTakenBack ? .seconds(25) : .milliseconds(300), policy: SyncSchedulePolicy(pollInterval: .milliseconds(100)))
    try await device.leave()
    let gate = Gate()
    device.settle = { await gate.hold() }

    let task = device.scheduler.start()
    try await SyncWorld.until("the refresh settles") { gate.isReached }
    if isTakenBack { task.expire() }
    try await Self.ended(task)

    #expect(task.completions == [false])
    try await Task.sleep(for: .milliseconds(50))
    let listed = device.world.provider.listings
    gate.open()
    try await Task.sleep(for: .milliseconds(400))
    #expect(device.world.provider.listings == listed, "neither a timer nor the pass that was cut short goes on")
    #expect(task.completions == [false])
    await device.close()
  }

  @Test func shouldEndACutRefreshOnlyOnceAndAsCutThoughItsWorkStopsAtOnce() async throws {
    let device = try await Device()
    try await device.leave()
    var isSettling = false
    device.settle = {
      isSettling = true
      try? await Task.sleep(for: .seconds(60))
    }
    let task = device.scheduler.start()
    try await SyncWorld.until("the refresh settles") { isSettling }

    task.expire()
    try await Self.ended(task)

    try await Task.sleep(for: .milliseconds(50))
    #expect(task.completions == [false])
    await device.close()
  }

  @Test func shouldNotBeginToLookOnceItsTimeIsOver() async throws {
    let device = try await Device(policy: SyncSchedulePolicy(pollInterval: .milliseconds(100)))
    try await device.leave()
    let gate = Gate()
    device.scheduler.answering = { await gate.hold() }
    let task = device.scheduler.start()
    try await SyncWorld.until("the next refresh is asked for") { gate.isReached }

    task.expire()
    try await Self.ended(task)
    let listed = device.world.provider.listings
    gate.open()
    try await Task.sleep(for: .milliseconds(400))

    #expect(task.completions == [false] && device.opened == 0)
    #expect(device.world.provider.listings == listed)
    await device.close()
  }

  @Test func shouldNotRunBesideAnAppInFront() async throws {
    let device = try await Device()
    try await device.attach()

    let task = device.scheduler.start()
    try await Self.ended(task)

    #expect(task.completions == [true] && device.opened == 0)
    await device.close()
  }

  @Test func shouldLeaveTheRuntimesToAnAppThatComesToTheFrontMeanwhile() async throws {
    let device = try await Device(policy: SyncSchedulePolicy(pollInterval: .milliseconds(100)))
    try await device.leave()
    let gate = Gate()
    device.settle = { await gate.hold() }
    let task = device.scheduler.start()
    try await SyncWorld.until("the refresh settles") { gate.isReached }

    await device.runtimes.phaseChanged(.active)
    gate.open()
    try await Self.ended(task)

    #expect(task.completions == [true])
    let listed = device.world.provider.listings
    try await SyncWorld.until("the open app goes on polling") { device.world.provider.listings > listed + 1 }
    await device.close()
  }

  @Test func shouldRegisterNothingWhereSyncNeverRuns() {
    let runtimes = SyncRuntimes(identity: .fixture, factory: nil)
    let scheduler = FakeRefreshScheduler()
    runtimes.refreshInBackground(Self.identifier, through: scheduler, opening: {}, settling: {})
    #expect(scheduler.registered.isEmpty && !runtimes.refreshesInBackground)
  }

  @Test func shouldFindTheIdentifierOnlyInABuildWithTheCapability() {
    let info: [String: Any] = [
      "CFBundleIdentifier": "dev.shadow.apps.shelltest", "UIBackgroundModes": ["remote-notification", "fetch"],
      "BGTaskSchedulerPermittedIdentifiers": ["dev.shadow.apps.shelltest.job.*", "dev.shadow.apps.shelltest.refresh"],
    ]
    #expect(BackgroundRefreshIdentifier.permitted(in: info) == "dev.shadow.apps.shelltest.refresh")
    #expect(BackgroundRefreshIdentifier.permitted(in: info.merging(["UIBackgroundModes": ["remote-notification"]]) { $1 }) == nil)
    #expect(BackgroundRefreshIdentifier.permitted(in: info.merging(["BGTaskSchedulerPermittedIdentifiers": ["dev.shadow.apps.shelltest.job.*"]]) { $1 }) == nil)
    #expect(BackgroundRefreshIdentifier.permitted(in: info.merging(["CFBundleIdentifier": "com.shadow.apps.shelltest"]) { $1 }) == nil)
    #expect(BackgroundRefreshIdentifier.permitted(in: nil) == nil)
  }
}
