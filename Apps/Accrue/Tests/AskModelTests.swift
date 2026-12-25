import AccrueCore
import Foundation
import ShadowAI
import ShadowAppShell
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowTestSupport
import Synchronization
import Testing

@testable import Accrue

nonisolated private struct AskCredentials: ModelCredentialSource {
  func credential(for provider: ModelProviderKind) async -> ProviderCredential? {
    ProviderCredential(origin: AskWorld.origin, secret: "sk-test")
  }
}

nonisolated final class AskLimits: Sendable {
  private let current: Mutex<SpendLimits>

  init(_ limits: SpendLimits) {
    current = Mutex(limits)
  }

  var value: SpendLimits {
    get { current.withLock { $0 } }
    set { current.withLock { $0 = newValue } }
  }
}

@MainActor
struct AskWorld {
  nonisolated static let origin = URL(string: "https://api.example.com")!
  nonisolated static let host = "api.example.com"
  nonisolated static let budget = MoneyFixture.main

  let clock: TestClock
  let opened: AccrueOpenedVault
  let context: AccrueScreenContext
  let provider = ScriptedModelProvider()
  let access: InsightAccess
  let providerReady: Flag
  let settlements = Recorded<Int>()
  let limits: AskLimits

  init(limits: SpendLimits = SpendLimits(), providerReady ready: Bool = true) async throws {
    let clock = TestClock(day: 0, minute: 360)
    let waitUntil: @Sendable (Date) async throws -> Void = { deadline in
      while clock.now() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }
    let opened = try await AccrueVaultOpener.open(
      .inMemory, clock: AccrueClock(now: clock.now, deviceZone: { TestClock.utc }, waitUntil: waitUntil))
    let context = AccrueScreenContext(opened)
    let euro = MoneyFixture.euro
    let settings = AccountSettingsRecord(timeZone: "UTC")
    try await context.writer.write { moment, transaction in
      _ = try settings.create(in: &transaction)
      try BudgetEdits.create(BudgetDraft(currency: euro, period: .monthly), id: Self.budget, today: moment.today, in: &transaction)
    }
    let providerReady = Flag()
    if ready { providerReady.set() }
    self.clock = clock
    self.opened = opened
    self.context = context
    self.providerReady = providerReady
    let limits = AskLimits(limits)
    self.limits = limits
    let settlements = settlements
    let settler = CostSettler(cooldown: .zero) { () async throws(StoreError) -> ReconciliationReport in
      settlements.append(1)
      throw StoreError.database("the test settles nothing")
    }
    access = Self.access(opened: opened, provider: provider, limits: limits, providerReady: providerReady, settler: settler)
  }

  static func access(opened: AccrueOpenedVault, provider: ScriptedModelProvider, limits: AskLimits, providerReady: Flag, settler: CostSettler?) -> InsightAccess {
    let store = opened.store
    let leases = LeaseClock(trusted: nil, device: opened.clock.now)
    let router: InsightEngine.RouterSource = {
      TaskRouter(
        configuration: TaskRouterConfiguration(provider: .anthropic, spendLimits: limits.value), anthropic: ProviderBinding(origin: origin, provider: provider),
        credentials: AskCredentials(), store: store, requestGuard: { _ in nil }, now: opened.clock.now)
    }
    let engine = InsightEngine(store: store, router: router, clock: leases)
    return InsightAccess(engine: engine, router: router, isProviderReady: { providerReady.isSet }, leases: leases, settler: settler)
  }

  var consents: InsightConsents {
    let store = context.store
    let call = InsightConsent.call
    return InsightConsents(
      granted: {
        try await store.read { transaction in
          try AIConsent.isGranted(provider: Self.host, dataClass: call.dataClass, currentSummary: call.disclosure, in: transaction) ? [call.dataClass] : []
        }
      },
      withdraw: { dataClass in
        try await store.write { transaction in
          try AIConsent.decide(.revoked, provider: Self.host, dataClass: dataClass, summary: call.disclosure, atMillis: 2, in: &transaction)
        }
      })
  }

  func model() -> AskModel {
    AskModel(context: context, access: access, consents: consents)
  }

  func allow(_ request: AIConsentRequest) async throws {
    try await context.store.write { transaction in
      try AIConsent.decide(.granted, provider: request.host, dataClass: request.dataClass, summary: request.disclosure, atMillis: 1, in: &transaction)
    }
  }

  func grant() async throws {
    try await allow(AIConsentRequest(provider: .anthropic, host: Self.host, dataClass: InsightConsent.call.dataClass, disclosure: InsightConsent.call.disclosure))
  }

  static func reply(answer: String = "Food took most of the month.", suggestions: String = "") -> String {
    #"{"answer":"\#(answer)","patterns":["Lunches cluster on weekdays."],"suggestions":[\#(suggestions)],"limitationNote":null}"#
  }

  var prompts: [String] { provider.requests.map { $0.messages.map(\.text).joined(separator: "\n") } }
}

@MainActor
@Suite("AskModel", TestTimeLimit.standard)
struct AskModelTests {
  private static let question = "Where did the money go this month?"

  private func running(_ world: AskWorld) async throws -> (AskModel, Task<Void, Never>) {
    let model = world.model()
    let task = Task { await model.run() }
    try await until("the board") { model.board.value != nil && model.setup != .checking }
    return (model, task)
  }

  private func answered(_ model: AskModel, _ count: Int, _ what: String) async throws {
    try await until(what) { model.board.value?.results.count == count && model.board.value?.requests.allSatisfy { $0.status == .succeeded } == true }
  }

  private func ask(_ model: AskModel, _ question: String = question) async {
    model.question = question
    await model.submit()
  }

  @Test("should hold a question for the call's consent, then ask it under the same id once allowed")
  func holdsForTheCallConsent() async throws {
    let world = try await AskWorld()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    #expect(model.setup == .ready(isAllowed: false))

    await ask(model)

    let prompt = try #require(model.consentPrompt)
    #expect(prompt.dataClass == InsightConsent.call.dataClass && prompt.host == AskWorld.host)
    #expect(model.board.value?.requests.isEmpty == true)
    #expect(world.provider.requests.isEmpty)

    world.provider.enqueueReply(AskWorld.reply())
    try await world.allow(prompt)
    model.consentPrompt = nil
    await model.consentAllowed()

    try await answered(model, 1, "the answer")
    let board = try #require(model.board.value)
    #expect(board.requests.map(\.status) == [.succeeded])
    #expect(board.results.first?.answer == "Food took most of the month.")
    #expect(board.request(for: try #require(board.results.first))?.question == Self.question)
    #expect(model.question.isEmpty)
    #expect(model.setup.isAllowed)
    #expect(world.provider.requests.count == 1)
    try await until("the attempt's calls priced") { !world.settlements.values.isEmpty }
  }

  @Test("should send merchants but never an expense's note, and ask for consent again once it is withdrawn")
  func keepsNotesOnTheDevice() async throws {
    let world = try await AskWorld()
    try await world.grant()
    try await MoneyFixture.expense(world.context, 1_840, note: "Lunch with Ana", merchant: "Corner Grill")
    let (model, task) = try await running(world)
    defer { task.cancel() }

    world.provider.enqueueReply(AskWorld.reply())
    await ask(model)
    try await answered(model, 1, "the answer")
    let prompt = try #require(world.prompts.last)
    #expect(prompt.contains("Corner Grill"))
    #expect(!prompt.contains("Lunch with Ana"))

    await model.withdrawConsent()
    #expect(model.setup == .ready(isAllowed: false) && model.asksBeforeReading)
    await ask(model, "Another question")
    #expect(model.consentPrompt?.dataClass == InsightConsent.call.dataClass)
    #expect(world.provider.requests.count == 1, "nothing more was sent")
  }

  @Test("should ask for the consent on saving a nightly question, save it only once allowed, and forget it once declined")
  func holdsTheScheduleForTheConsent() async throws {
    let world = try await AskWorld()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    model.isEditingSchedule = true

    await model.saveSchedule(question: "How did today go?", minuteOfDay: 1_260)
    #expect(model.consentPrompt != nil && model.isEditingSchedule)
    #expect(model.board.value?.schedule == nil)
    model.consentPrompt = nil

    await model.requestConsent()
    try await world.allow(try #require(model.consentPrompt))
    model.consentPrompt = nil
    await model.consentAllowed()
    #expect(model.isEditingSchedule, "allowing it later from the switch saves nothing by itself")

    await model.saveSchedule(question: "How did today go?", minuteOfDay: 1_260)
    #expect(!model.isEditingSchedule)
    try await until("the schedule") { model.board.value?.schedule?.minuteOfDay == 1_260 }
  }

  @Test("should bring the consent on request, and none once it is granted")
  func requestsTheConsent() async throws {
    let world = try await AskWorld()
    let (model, task) = try await running(world)
    defer { task.cancel() }

    await model.requestConsent()
    let prompt = try #require(model.consentPrompt)
    #expect(ConsentDisclosure(prompt, among: ConsentDisclosure.accrue) == .accrueInsights, "the consent sheet has words for it")
    try await world.allow(prompt)
    model.consentPrompt = nil
    await model.consentAllowed()
    #expect(model.setup == .ready(isAllowed: true) && world.provider.requests.isEmpty, "no question was held")

    await model.requestConsent()
    #expect(model.consentPrompt == nil)
  }

  @Test("should keep a suggestion for a budget of the vault, link it, and drop one that names nothing here")
  func keepsKnownSuggestions() async throws {
    let world = try await AskWorld()
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    let known = #"{"kind":"adjust_budget","targetId":"\#(AskWorld.budget.uuidString.lowercased())","text":"Set a limit for your euros."}"#
    let unknown = #"{"kind":"adjust_budget","targetId":"\#(UUID().uuidString.lowercased())","text":"Lower the other one."}"#
    let reply = AskWorld.reply(suggestions: "\(known),\(unknown)")
    #expect(StructuredSchema.validate(Data(reply.utf8), against: InsightPrompt.schema).isEmpty)

    world.provider.enqueueReply(reply)
    await ask(model)
    try await answered(model, 1, "the answer")
    let suggestions = try #require(model.board.value?.results.first?.suggestions)
    #expect(suggestions.map(\.text) == ["Set a limit for your euros."])
    #expect(AskSuggestionLink(try #require(suggestions.first))?.route == .money(.budget(AskWorld.budget)))
  }

  @Test("should cancel a running question, then ask it again")
  func cancelsAndRetries() async throws {
    let world = try await AskWorld()
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    world.provider.enqueue([.delay(.seconds(60))] + ScriptedModelProvider.reply(AskWorld.reply()))

    await ask(model)
    try await until("the running question with its call taken by the provider") {
      model.board.value?.active?.status == .running && world.provider.requests.count == 1
    }
    let running = try #require(model.board.value?.active)

    await model.cancel(running)
    try await until("the cancelled question") { model.board.value?.requests.first?.status == .cancelled }
    #expect(model.board.value?.results.isEmpty == true)

    world.provider.enqueueReply(AskWorld.reply())
    let cancelled = try #require(model.board.value?.requests.first)
    await model.retry(cancelled)
    try await answered(model, 1, "the answer")
    #expect(model.board.value?.requests.map(\.run) == [2])
    #expect(model.board.value?.active == nil)
    #expect(world.provider.requests.count == 2)
  }

  @Test("should read again when the running question's lease lapses, then let a new question be asked and ask the lapsed one again")
  func asksPastALapsedLease() async throws {
    let world = try await AskWorld()
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    world.provider.enqueue([.delay(.seconds(60))] + ScriptedModelProvider.reply(AskWorld.reply()))

    await ask(model)
    try await until("the running question with its call begun") { model.board.value?.active.map { $0.status == .running && $0.cost.pendingCalls == 1 } == true }
    model.question = "Another question"
    #expect(!model.canSubmit, "one question runs at a time")

    let raised = SpendLimits(daily: Cost(nanoUSD: 7_000_000_000))
    world.limits.value = raised
    world.clock.set(day: 0, minute: 400)
    try await until("the lapsed lease, read again with no write and priced under the raised limit") {
      model.board.value?.active?.status == .queued && model.spend?.limits == raised
    }
    #expect(model.canSubmit, "a queued request whose lease lapsed does not block asking")

    let lapsed = try #require(model.board.value?.active)
    await model.retry(lapsed)
    #expect(model.notice == .alreadyRunning, "its attempt still runs on this device")
    await model.cancel(lapsed)
    try await until("the cancelled question") { model.board.value?.requests.first?.status == .cancelled }
  }

  @Test("should show a blocked answer as failed and ask it again on retry")
  func retriesAFailure() async throws {
    let world = try await AskWorld()
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    world.provider.enqueueReply(AskWorld.reply(answer: "You are careless with money."))

    await ask(model)
    try await until("the failure") { model.board.value?.active?.status == .failed(code: "insight.guardrail_blocked") }
    #expect(model.board.value?.results.isEmpty == true)
    #expect(model.canSubmit == false, "an empty question cannot be asked")

    world.provider.enqueueReply(AskWorld.reply())
    await model.retry(try #require(model.board.value?.active))
    try await answered(model, 1, "the answer")
    #expect(model.board.value?.active == nil)
  }

  @Test("should wait at the spend cap without asking")
  func waitsAtTheSpendCap() async throws {
    let world = try await AskWorld(limits: SpendLimits(daily: Cost.zero))
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    #expect(model.spend?.decision == .dailyLimitReached(spent: .zero, limit: .zero))

    await ask(model)

    #expect(model.notice == .waitingForSpend(.dailyLimitReached(spent: .zero, limit: .zero)))
    #expect(model.board.value?.requests.isEmpty == true)
    #expect(world.provider.requests.isEmpty)
    #expect(model.question == Self.question, "the question stays for a later try")
  }

  @Test("should offer the provider connection and ask nothing without a key")
  func needsAProvider() async throws {
    let world = try await AskWorld(providerReady: false)
    let (model, task) = try await running(world)
    defer { task.cancel() }
    #expect(model.setup == .noProvider)
    model.question = Self.question
    #expect(!model.canSubmit)
    await model.submit()
    #expect(world.provider.requests.isEmpty && model.consentPrompt == nil)

    world.providerReady.set()
    await model.refreshSetup()
    #expect(model.setup == .ready(isAllowed: false))
    #expect(model.canSubmit)
  }

  @Test("should hold the Ask screen and the nightly question while OpenRouter has a key but no model for any pace, and go on once one pace has a model")
  func shouldWaitForAnOpenRouterModel() async throws {
    let suite = "com.shadow.apps.accrue.tests.ask-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let ai = AIServices(
      identity: .accrue, keys: .standard(store: InMemorySecureStore()), settingsStore: AISettingsStore(identity: .accrue, defaults: defaults),
      transport: StubHTTPExchangeTransport(), disclosures: ConsentDisclosure.accrue, requestGuard: { _ in nil })
    try ai.saveKey(try #require(ai.keys.makeCredential("sk-or-test", for: .openRouter)), for: .openRouter)
    ai.update { $0.provider = .openRouter }
    let world = try await AskWorld()
    try await world.grant()
    let live = AccrueInsights.access(store: world.opened.store, clock: world.opened.clock, ai: ai, trustedClock: nil)
    let access = InsightAccess(
      engine: world.access.engine, router: world.access.router, isProviderReady: live.isProviderReady, leases: world.access.leases, settler: world.access.settler)
    let model = AskModel(context: world.context, access: access, consents: world.consents)
    let task = Task { await model.run() }
    defer { task.cancel() }
    try await until("the board") { model.board.value != nil && model.setup != .checking }
    #expect(ai.hasUsableProvider)
    #expect(model.setup == .noProvider)
    await model.setSchedule(question: "How did this week go?", minuteOfDay: 120)
    try await until("the schedule") { model.board.value?.schedule != nil }
    world.clock.set(day: 1, minute: 130)

    await AccrueInsights.runForeground(access: access, vault: world.opened, resume: false)
    #expect(world.provider.requests.isEmpty)
    #expect(model.board.value?.requests.isEmpty == true)

    ai.update { $0.assignments.models[Pace.allCases[0]] = "vendor/model" }
    await model.refreshSetup()
    #expect(model.setup == .ready(isAllowed: true))
    world.provider.enqueueReply(AskWorld.reply())
    await AccrueInsights.runForeground(access: access, vault: world.opened, resume: false)
    try await answered(model, 1, "the night's answer")
    #expect(model.board.value?.requests.first?.kind == .scheduled)
  }

  @Test("should accept a question of 1 to 2,000 characters counted as the reference counts them")
  func boundsTheQuestion() async throws {
    let world = try await AskWorld()
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    for (text, allowed) in [("", false), ("   ", false), ("?", true), (String(repeating: "é", count: 2_000), true), (String(repeating: "a", count: 2_001), false)] {
      model.question = text
      #expect(model.canSubmit == allowed, "\(text.unicodeScalars.count) characters")
    }
  }

  @Test("should run the standing question's due night only once the app is in the foreground")
  func runsTheNightAtForeground() async throws {
    let world = try await AskWorld()
    try await world.grant()
    let (model, task) = try await running(world)
    defer { task.cancel() }
    await model.setSchedule(question: "  How did this week go?  ", minuteOfDay: 120)
    try await until("the schedule") { model.board.value?.schedule?.question == "How did this week go?" }

    let insights = AccrueInsights { _ in world.access }
    world.clock.set(day: 1, minute: 130)
    world.provider.enqueueReply(AskWorld.reply())
    await insights.follow(world.opened)
    #expect(world.provider.requests.isEmpty, "nothing runs in the background")
    try await until("the leftovers priced on follow") { world.settlements.values.count == 1 }

    await insights.phaseChanged(isActive: true)

    try await answered(model, 1, "the night's answer")
    let request = try #require(model.board.value?.requests.first)
    #expect(request.kind == .scheduled && request.target == .night(TestClock.day(1)))

    try await until("the night's calls priced after the run") { world.settlements.values.count >= 2 }
    await insights.phaseChanged(isActive: true)
    #expect(world.provider.requests.count == 1, "a night runs once")

    await model.clearSchedule()
    try await until("the schedule off") { model.board.value?.schedule?.active == false }
  }
}

@Suite("AskSuggestionLink", TestTimeLimit.quick)
@MainActor
struct AskSuggestionLinkTests {
  private func link(_ kind: InsightSuggestionKind, _ target: String) -> AskSuggestionLink? {
    AskSuggestionLink(InsightSuggestion(kind: .known(kind), target: target, text: ""))
  }

  @Test("should link each suggestion to the screen where the owner makes the change")
  func linksSuggestions() throws {
    let id = UUID()
    #expect(link(.adjustBudget, id.uuidString)?.route == .money(.budget(id)))
    #expect(link(.reviewSubscription, id.uuidString)?.route == .money(.subscription(id)))
    #expect(link(.adjustGoal, id.uuidString)?.route == .money(.goal(id)))
    let scope = ExpenseListScope(filter: ExpenseFilter(categories: [MoneyFixture.food]))
    #expect(link(.reviewCategory, MoneyFixture.food.key)?.route == .money(.expenses(scope)))
    #expect(link(.adjustBudget, id.uuidString.lowercased())?.route == .money(.budget(id)), "ids are sent in lower case")
  }

  @Test("should label every link in its own words")
  func labelsEveryLink() {
    let labels = InsightSuggestionKind.allCases.compactMap { link($0, $0 == .reviewCategory ? "food" : UUID().uuidString)?.label }
    #expect(labels.count == InsightSuggestionKind.allCases.count && Set(labels).count == labels.count)
  }

  @Test("should offer no link for a kind this build does not know or a target it cannot open")
  func dropsUnknownTargets() {
    #expect(AskSuggestionLink(InsightSuggestion(kind: .unknown("close_account"), target: UUID().uuidString, text: "")) == nil)
    for kind in [InsightSuggestionKind.adjustBudget, .reviewSubscription, .adjustGoal] {
      #expect(link(kind, "food") == nil && link(kind, "") == nil, "\(kind)")
    }
    #expect(link(.reviewCategory, "") == nil)
  }
}
