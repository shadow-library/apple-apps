import Foundation
import NovelForgeCore
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowJobs
import ShadowNetworking
import ShadowStore
import ShadowTestSupport
import Synchronization
import Testing

@testable import NovelForge

/// `AIServices` over an in-memory keychain, with or without an Anthropic key; every call shares one defaults suite, emptied first.
@MainActor
enum ProviderGateServices {
  private static let suite = "com.shadow.apps.novelforge.tests.provider-gate"

  static func make(keyed: Bool) throws -> AIServices {
    UserDefaults().removePersistentDomain(forName: suite)
    let defaults = try #require(UserDefaults(suiteName: suite))
    let services = AIServices(
      identity: .novelForge, keys: .standard(store: InMemorySecureStore()), settingsStore: AISettingsStore(identity: .novelForge, defaults: defaults),
      transport: URLSessionTransport(), disclosures: ConsentDisclosure.novelForge, requestGuard: { _ in nil })
    if keyed { try connect(services) }
    return services
  }

  static func connect(_ services: AIServices) throws {
    try services.saveKey(try #require(services.keys.makeCredential("sk-ant-test", for: .anthropic)), for: .anthropic)
  }
}

private struct GateCredentials: ModelCredentialSource {
  func credential(for provider: ModelProviderKind) async -> ProviderCredential? {
    guard let origin = URL(string: "https://api.anthropic.com") else { return nil }
    return ProviderCredential(origin: origin, secret: "sk-test")
  }
}

/// A vault with one drafted chapter whose runtime calls a model that always fails, so a run that starts ends as one attempt.
@MainActor
private struct GateWorld {
  let store: VaultStore
  let novel: UUID
  let host: String
  let provider: ScriptedModelProvider
  let runtime: JobRuntime

  var context: NovelContext { NovelContext(store: store, novel: novel) }

  static func make(platform: JobPlatform, granted: Bool) async throws -> GateWorld {
    let store = try NovelForgeStore.openInMemory()
    let novel = try await store.writeDomain { transaction throws(DomainError) in try Library.create(NewNovel(title: "Ashfall"), in: &transaction) }
    _ = try await store.write { transaction in
      try ChapterDrafts.save(novel: novel, chapter: 1, DraftEdit(body: "The tide came in. It went out again."), base: nil, at: Date(), in: &transaction)
    }
    let provider = ScriptedModelProvider(calls: Array(repeating: [.failure(.server(status: 500))], count: 4))
    let origin = try #require(URL(string: "https://api.anthropic.com"))
    let binding = try #require(ProviderBinding(origin: origin, provider: provider))
    let consent = ConsentDisclosure.novelText
    let clock = LeaseClock(trusted: nil)
    let runtime = JobRuntime(store: store, clock: clock, platform: platform, takeOverDelay: .milliseconds(20)) { () throws(JobEngineError) -> JobEngine in
      try JobEngine(
        store: store,
        router: { requestGuard in
          TaskRouter(
            configuration: TaskRouterConfiguration(provider: .anthropic), anthropic: binding, openRouter: nil, credentials: GateCredentials(), store: store,
            requestGuard: requestGuard)
        }, consent: consent.requirement, clock: clock, ageGate: AgeGate(passed: true))
    }
    let world = GateWorld(store: store, novel: novel, host: binding.host, provider: provider, runtime: runtime)
    if granted { try await world.grantConsent() }
    await runtime.launch()
    return world
  }

  func grantConsent() async throws {
    let (consent, host) = (ConsentDisclosure.novelText, host)
    try await store.write { transaction in
      try AIConsent.decide(.granted, provider: host, dataClass: consent.dataClass, summary: consent.id, atMillis: 2, in: &transaction)
    }
  }

  /// A generation the worker would run, queued with no worker named, as an iPhone's Waiting on you lists it.
  func queuedGeneration() async throws -> PendingJob {
    let engine = try #require(runtime.engine)
    let job = try await engine.request(NovelJobRequest(kind: .generate, novel: novel, chapter: 1, fingerprint: "gate-test")).ref
    let wait = JobWait(starter: .noWorker, requested: nil, stopped: nil)
    return PendingJob(chapter: 1, line: ChapterJobLine(job: job, kind: .generate, state: .queued(wait), actions: [.runHere, .cancel]))
  }

  func attempts(of job: EntityRef) async throws -> Int {
    try await store.load(JobDetail.self, JobDetailQuery(job: job, now: runtime.clock.now())).attempts.value?.count ?? 0
  }

  func jobs() async throws -> [ChapterJob] {
    let query = ChapterJobBoardQuery(novel: novel, chapter: 1, replica: store.replica, now: runtime.clock.now())
    return try await store.load(ChapterJobBoard.self, query).jobs.value ?? []
  }
}

@MainActor
@Suite("Provider gate", TestTimeLimit.standard)
struct ProviderGateTests {
  @Test("should hold Run on This Device in Waiting on you for a provider and start it only once one is connected")
  func shouldHoldAPendingStartForAProvider() async throws {
    let world = try await GateWorld.make(platform: .phone, granted: true)
    defer { world.runtime.shutDown() }
    let services = try ProviderGateServices.make(keyed: false)
    let actions = PendingActions()
    let job = try await world.queuedGeneration()

    await actions.perform(.runHere, on: job, novel: world.novel, runtime: world.runtime, services: services)

    #expect(actions.gate.needsProvider && actions.failure == nil)
    #expect(try await world.attempts(of: job.line.job) == 0 && world.provider.requests.isEmpty)

    try ProviderGateServices.connect(services)
    await actions.gate.providerConnected()
    try await JobsWait.until("the held start runs") { try await world.attempts(of: job.line.job) == 1 }
    await actions.gate.providerConnected()
    #expect(try await world.attempts(of: job.line.job) == 1)
  }

  @Test("should present the consent a start by hand is refused for and start it once sending is allowed")
  func shouldPresentTheConsentAStartIsRefusedFor() async throws {
    let world = try await GateWorld.make(platform: .phone, granted: false)
    defer { world.runtime.shutDown() }
    let services = try ProviderGateServices.make(keyed: true)
    let actions = PendingActions()
    let job = try await world.queuedGeneration()

    await actions.perform(.runHere, on: job, novel: world.novel, runtime: world.runtime, services: services)

    #expect(!actions.gate.needsProvider && actions.gate.consent?.host == world.host && actions.failure == nil)
    #expect(try await world.attempts(of: job.line.job) == 0)

    try await world.grantConsent()
    actions.gate.consent = nil
    world.runtime.consentAllowed()
    await actions.gate.consentAllowed()
    try await JobsWait.until("the held start runs once allowed") { try await world.attempts(of: job.line.job) == 1 }
  }

  @Test("should run nothing held once Review Permission asks for the consent the runtime waits for")
  func shouldDropTheHeldStartForReviewPermission() async throws {
    let gate = ProviderGate()
    var runs = 0
    await gate.start(providerReady: false) { _ in
      runs += 1
      return nil
    }
    #expect(gate.needsProvider && runs == 0)

    gate.ask(nil)
    await gate.providerConnected()
    await gate.consentAllowed()
    #expect(runs == 0)
  }

  @Test("should not hold an action again over one asked for while it ran")
  func shouldKeepTheNewerAskOverAnActionThatEndsLater() async throws {
    let gate = ProviderGate()
    let latch = GateLatch()
    let request = AIConsentRequest(provider: .anthropic, host: "api.anthropic.com", dataClass: "novel_text", disclosure: "novel-text")
    var (first, second) = (0, 0)
    let running = Task {
      await gate.start(providerReady: true) { _ in
        first += 1
        await latch.wait()
        return request
      }
    }
    try await JobsWait.until("the first start is under way") { latch.isWaiting }
    await gate.start(providerReady: false) { _ in
      second += 1
      return nil
    }
    latch.open()
    await running.value

    #expect(gate.consent == nil && gate.needsProvider)
    await gate.providerConnected()
    await gate.consentAllowed()
    #expect(first == 1 && second == 1)

    let asking = Task {
      await gate.start(providerReady: true) { _ in
        first += 1
        await latch.wait()
        return request
      }
    }
    try await JobsWait.until("the next start is under way") { latch.isWaiting }
    gate.ask(nil)
    latch.open()
    await asking.value

    #expect(gate.consent == nil)
    await gate.consentAllowed()
    #expect(first == 2)
  }

  @Test("should ask for a provider only for a review this device starts and record no job until one is connected")
  func shouldGateAReviewThisDeviceStarts() async throws {
    let world = try await GateWorld.make(platform: .mac, granted: true)
    defer { world.runtime.shutDown() }
    let phone = JobRuntime(store: world.store, clock: world.runtime.clock, platform: .phone) { () throws(JobEngineError) -> JobEngine in throw .heldByAnotherProcess }
    let services = try ProviderGateServices.make(keyed: false)

    #expect(!ChecksModel.providerReady(for: .judge, services: services, runtime: world.runtime))
    #expect(!ChecksModel.providerReady(for: .editorial, services: services, runtime: nil))
    #expect(ChecksModel.providerReady(for: .judge, services: services, runtime: phone))
    #expect(ChecksModel.providerReady(for: .readability, services: services, runtime: world.runtime))

    let model = ChecksModel(context: world.context, chapter: 1)
    let gate = ProviderGate()
    let runs = GateRuns()
    await gate.start(providerReady: ChecksModel.providerReady(for: .judge, services: services, runtime: world.runtime)) { clearance in
      let requester = ChecksModel.requester(store: world.store, novel: world.novel, chapter: 1, engine: world.runtime.engine, startsHere: true, cleared: clearance) {
        runs.handles.append($0)
      }
      return await model.run(.judge, pace: nil, runsJobs: true, using: requester)
    }
    #expect(gate.needsProvider && model.refusal == nil)
    #expect(try await world.jobs().isEmpty)

    await gate.providerConnected()
    #expect(try await world.jobs().count == 1 && runs.handles.count == 1)
    for handle in runs.handles { _ = await handle.result }
  }

  @Test("should answer the consent a review started here is refused for instead of showing a refusal")
  func shouldAnswerTheConsentOfAReview() async throws {
    let world = try await GateWorld.make(platform: .mac, granted: false)
    defer { world.runtime.shutDown() }
    let model = ChecksModel(context: world.context, chapter: 1)
    let requester = ChecksModel.requester(
      store: world.store, novel: world.novel, chapter: 1, engine: world.runtime.engine, startsHere: true, cleared: try await providerClearance()
    ) { _ in }

    let consent = await model.run(.judge, pace: nil, runsJobs: true, using: requester)

    #expect(consent?.host == world.host && model.refusal == nil && model.starting == nil)
    #expect(world.provider.requests.isEmpty)
  }

  @Test("should run Read Again in Finalize only behind the provider gate")
  func shouldGateReadAgain() async throws {
    let world = try await GateWorld.make(platform: .phone, granted: true)
    defer { world.runtime.shutDown() }
    let services = try ProviderGateServices.make(keyed: false)
    let gate = ProviderGate()
    let job = try await world.queuedGeneration()
    var refusal: PresentedError?

    await gate.start(.retryRead(novel: world.novel, chapter: 1, shown: job.line.job), on: world.runtime, services: services) { refusal = $0 }

    #expect(gate.needsProvider && refusal == nil && world.provider.requests.isEmpty)
    try ProviderGateServices.connect(services)
    await gate.providerConnected()
    #expect(refusal == JobsErrors.readNeedsApproval)
  }

  @Test("should hold Summarize with AI for a provider and present the consent its call is refused for")
  func shouldGateSummarize() async throws {
    let world = try await AmendWorld.make()
    try await world.draft()
    let calls = SummarizeCalls()
    let model = world.summaryModel { _, _ throws(ReviewRequestError) in
      calls.count.withLock { $0 += 1 }
      throw .model(code: "routing.consent_required", description: "consent")
    }
    await model.load()
    let gate = ProviderGate()
    let request = AIConsentRequest(provider: .anthropic, host: "api.anthropic.com", dataClass: "novel_text", disclosure: "novel-text")

    await gate.start(providerReady: false) { await model.summarize(cleared: $0, consent: { request }) }
    #expect(gate.needsProvider && calls.count.withLock { $0 } == 0)

    await gate.providerConnected()
    #expect(calls.count.withLock { $0 } == 1 && gate.consent == request && model.failure == nil && model.phase == .ready)

    await model.summarize(cleared: try await providerClearance(), consent: { nil })
    #expect(model.failure != nil)
  }

  @Test("should show the read's line in Finalize while no device runs it, and the spinner while one does or this one starts it")
  func shouldShowTheWaitingRead() throws {
    let job = EntityRef(kind: JobSchema.jobKind, key: EntityKey(uuid: UUID.v7()))
    func line(_ state: ChapterJobLine.State, kind: NovelJobKind = .finalizeReview) -> ChapterJobLine {
      ChapterJobLine(job: job, kind: kind, state: state, actions: [.runHere, .cancel])
    }
    func queued(_ starter: JobWait.Starter) -> ChapterJobLine.State { .queued(JobWait(starter: starter, requested: nil, stopped: nil)) }

    for starter in [JobWait.Starter.noWorker, .you, .worker("Studio"), .worker(nil), .requester(nil)] {
      #expect(FinalizePresentation.waitingRead([line(queued(starter))], runsJobs: true) != nil, "\(starter)")
    }
    #expect(FinalizePresentation.waitingRead([line(.waitingForConsent)], runsJobs: true) != nil)
    #expect(FinalizePresentation.waitingRead([line(.interrupted(JobStop(step: nil, at: nil, released: true)))], runsJobs: true) != nil)
    #expect(FinalizePresentation.waitingRead([line(queued(.here))], runsJobs: false) != nil)

    #expect(FinalizePresentation.waitingRead([line(queued(.here))], runsJobs: true) == nil)
    #expect(FinalizePresentation.waitingRead([line(.runningHere(nil))], runsJobs: true) == nil)
    #expect(FinalizePresentation.waitingRead([line(.runningOnAnotherDevice(JobElsewhere(device: nil, step: nil, renewed: nil)))], runsJobs: true) == nil)
    #expect(FinalizePresentation.waitingRead([line(.failed(nil))], runsJobs: true) == nil)
    #expect(FinalizePresentation.waitingRead([line(queued(.noWorker), kind: .generate)], runsJobs: true) == nil)
  }

  /// Starts by hand need a `ProviderClearance`, which only the gate makes; this lists the calls that still reach a start without one: PlanStart's legacy
  /// job-line wrappers, the engine calls inside the runtime and the gated models, and the chat's and continued processing's own `resume`.
  @Test("should start job lines, reviews and summaries by hand only through the provider gate")
  func shouldStartByHandOnlyThroughTheGate() throws {
    let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Sources").standardizedFileURL
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    let start =
      /[\w)\]?!](?:\s*\n\s*)?\.\s*(?:(?:runHere|resume|tryAgain|retryRead|resumeHere|requestReview|queueReview|summarize)\s*\(|run\s*\(\s*job\s*:)/
    var found: [String: Int] = [:]
    for case let url as URL in files where url.pathExtension == "swift" {
      let count = try String(contentsOf: url, encoding: .utf8).matches(of: start).count
      if count > 0 { found[url.lastPathComponent] = count }
    }
    #expect(
      found == [
        "PlanStart.swift": 3, "JobRuntime.swift": 7, "ChecksModel.swift": 2, "SummarizeModel.swift": 1, "SummarizeSheet.swift": 1, "ChatSessionModel.swift": 1,
        "ChatTurnStatusView.swift": 1, "ContinuedProcessingHost.swift": 1,
      ], "a new start by hand goes through ProviderGate")
  }

  @Test("should name every job line action novelforge.<area>.<screen>.<element>.row.<key>")
  func shouldNameJobLineActions() throws {
    let job = EntityRef(kind: JobSchema.jobKind, key: EntityKey(uuid: UUID.v7()))
    var review = ChapterJobLine(job: job, kind: .review, state: .waitingForConsent, actions: [])
    review.reviewKind = .judge
    let read = ChapterJobLine(job: job, kind: .finalizeReview, state: .waitingForConsent, actions: [])
    let actions: [ChapterJobLine.Action] = [.cancel, .runHere, .resume, .allow, .tryAgain, .retryRead]
    let ids =
      actions.flatMap { action in
        [ChapterAccessibilityID.JobLineScreen.strip, .checks, .finalize].flatMap { screen in [review.identifier(action, on: screen), read.identifier(action, on: screen)] }
      } + actions.map { read.pendingIdentifier($0, chapter: 3) }

    #expect(Set(ids).count == ids.count)
    for id in ids { #expect(id.wholeMatch(of: /novelforge(\.[a-z0-9]+(-[a-z0-9]+)*){3}\.row\.[a-z0-9]+(-[a-z0-9]+)*/) != nil, "\(id)") }
    #expect(review.identifier(.runHere, on: .checks) == "novelforge.chapters.checks.run-here.row.review-judge")
    #expect(read.pendingIdentifier(.retryRead, chapter: 3) == "novelforge.pending.waiting.read-again.row.chapter-3-finalize-review")
  }
}

@MainActor
private final class GateRuns {
  var handles: [JobRunHandle] = []
}

@MainActor
private final class GateLatch {
  private var waiting: CheckedContinuation<Void, Never>?

  var isWaiting: Bool { waiting != nil }

  func wait() async {
    await withCheckedContinuation { waiting = $0 }
  }

  func open() {
    waiting?.resume()
    waiting = nil
  }
}

/// A clearance as a gate whose provider is ready hands it, for tests that start what the gate holds.
@MainActor
func providerClearance() async throws -> ProviderClearance {
  var cleared: ProviderClearance?
  await ProviderGate().start(providerReady: true) { clearance in
    cleared = clearance
    return nil
  }
  return try #require(cleared)
}

private final class SummarizeCalls: Sendable {
  let count = Mutex(0)
}
