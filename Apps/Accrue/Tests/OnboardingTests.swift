import AccrueCore
import Foundation
import ShadowStore
import ShadowSyncRuntime
import Testing

@testable import Accrue

@Suite("OnboardingDraft", TestTimeLimit.quick)
struct OnboardingDraftTests {
  private static let english = AmountFormat(decimalSeparator: ".", groupingSeparator: ",")
  private static let german = AmountFormat(decimalSeparator: ",", groupingSeparator: ".")

  private func draft(format: AmountFormat = english) -> OnboardingDraft {
    OnboardingDraft(currency: MoneyFixture.euro, timeZone: "UTC", format: format)
  }

  @Test("should read Home's limit exactly in the home currency, and leave it unset when the field is empty")
  func readsTheLimit() {
    var draft = draft(format: Self.german)
    #expect(draft.budgetLimit == .success(nil) && draft.homeLimitMinor == nil && draft.problem(at: .budget) == nil)
    draft.budgetText = "  1.500,5 "
    #expect(draft.homeLimitMinor == 150_050)
    draft.budgetText = "0"
    #expect(draft.problem(at: .budget) == .budgetZero)
    draft.budgetText = "-5"
    #expect(draft.problem(at: .budget) == .budgetAmount(.negative))
    draft.budgetText = "12.50"
    draft.currency = MoneyFixture.yen
    #expect(draft.problem(at: .budget) == .budgetAmount(.misplacedGrouping), "the German grouping separator")
    draft.budgetText = "12,50"
    #expect(draft.problem(at: .budget) == .budgetAmount(.tooPrecise(allowedPlaces: 0)), "a currency changed after the limit was typed")
    draft.budgetText = "1500"
    #expect(draft.homeLimitMinor == 1_500)
  }

  @Test("should be complete only while no step has a problem, and find one only at the budget")
  func findsProblems() {
    var draft = draft()
    #expect(draft.isComplete)
    draft.budgetText = "12.5.0"
    #expect(!draft.isComplete)
    #expect(OnboardingStep.allCases.filter { draft.problem(at: $0) != nil } == [.budget])
  }

  @Test("should enable the home currency first, then the others in the order offered, each once")
  func ordersCurrencies() {
    var draft = draft()
    draft.otherCurrencies = ["GBP", "EUR", "USD"].compactMap(CurrencyCode.init).reduce(into: []) { $0.insert($1) }
    #expect(draft.enabledCurrencies == ["EUR", "USD", "GBP"].compactMap(CurrencyCode.init))
    #expect(draft.settings == AccountSettingsRecord(defaultCurrency: MoneyFixture.euro, enabledCurrencies: draft.enabledCurrencies, timeZone: "UTC"))
  }

  @Test("should default the home currency to the locale's when it is offered, else to the euro")
  func picksTheStandardCurrency() {
    #expect(SettingsCurrencies.standard(for: Locale(identifier: "en_GB")) == CurrencyCode("GBP"))
    #expect(SettingsCurrencies.standard(for: Locale(identifier: "es_AR")) == CurrencyCode("EUR"), "the peso is not offered")
  }
}

@MainActor
@Suite("OnboardingCopy", TestTimeLimit.quick)
struct OnboardingCopyTests {
  private let bundle = Bundle(for: OnboardingModel.self)

  private func hasCopy(_ text: String) -> Bool {
    !text.isEmpty && bundle.localizedString(forKey: text, value: "missing", table: "Onboarding") != "missing"
  }

  @Test("should have words in Onboarding.xcstrings for every step and for a zero limit")
  func coversEveryCase() {
    for step in OnboardingStep.allCases {
      #expect(hasCopy(OnboardingCopy.title(step)) && hasCopy(OnboardingCopy.subtitle(step)) && hasCopy(OnboardingCopy.footNote(step)), "\(step)")
    }
    let draft = OnboardingDraft(currency: MoneyFixture.euro, timeZone: "UTC", format: AmountFormat(locale: MoneyFixture.english))
    #expect(hasCopy(OnboardingCopy.problem(.budgetZero, in: draft)))
    #expect(!hasCopy("A step the catalogue never had"), "a missing key reads as missing")
  }
}

@MainActor
@Suite("OnboardingModel", TestTimeLimit.standard)
struct OnboardingModelTests {
  private func model(_ world: SettingsWorld) -> OnboardingModel {
    let model = OnboardingModel(context: world.context, locale: MoneyFixture.english)
    model.start()
    return model
  }

  private func walk(_ model: OnboardingModel) {
    while let next = model.next {
      model.advance()
      #expect(model.step == next, "stuck at \(model.step) with \(String(describing: model.problem))")
      guard model.step == next else { return }
    }
  }

  @Test("should create the settings, Home and its limit in one write, on the chosen zone's day")
  func createsTheVault() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = model(world)
    #expect(model.draft.currency == CurrencyCode("USD"))
    #expect(model.draft.timeZone == TestClock.utc.identifier, "the device's zone")
    let pound = try #require(CurrencyCode("GBP"))
    model.draft.timeZone = "Europe/Berlin"
    model.draft.currency = pound
    model.draft.otherCurrencies = [MoneyFixture.euro]
    model.setBudgetText("1,250.50")
    walk(model)
    let store = world.context.store
    let seen = Recorded<SetUp>()
    let observing = Task { for try await state in store.observeReads(SetUp.read) { seen.append(state) } }
    defer { observing.cancel() }
    try await until("the empty vault") { seen.values.count == 1 }

    #expect(await model.finish())

    #expect(try await world.record() == AccountSettingsRecord(defaultCurrency: pound, enabledCurrencies: [pound, MoneyFixture.euro], timeZone: "Europe/Berlin"))
    let home = try #require(try await world.home())
    #expect(home.currency == pound && home.record.createdOn == TestClock.day0 && home.record.period == .monthly)
    #expect(home.limitMinor(on: TestClock.day0) == 125_050, "the first limit holds from this month on")
    #expect(home.pendingLimit(on: TestClock.day0) == nil)
    #expect(model.failure == nil)
    try await until("the vault set up") { seen.values.last?.hasSettings == true }
    let whole = [SetUp(hasSettings: false, limits: []), SetUp(hasSettings: true, limits: [125_050])]
    #expect(seen.values.allSatisfy(whole.contains), "no reader sees settings without Home and its limit")
  }

  nonisolated private struct SetUp: Equatable, Sendable {
    let hasSettings: Bool
    let limits: [Int64?]

    @Sendable
    static func read(_ transaction: ReadTransaction) throws -> SetUp {
      SetUp(
        hasSettings: try !OnboardingStanding.isNeeded(in: transaction),
        limits: try Budgets.live(in: transaction).home.map { [$0.limitMinor(on: TestClock.day0)] } ?? [])
    }
  }

  @Test("should write Home without a limit when the limit is skipped")
  func skipsTheLimit() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = model(world)
    walk(model)

    #expect(await model.finish())

    let home = try #require(try await world.home())
    #expect(home.currency == CurrencyCode("USD") && home.limitMinor(on: TestClock.day0) == nil)
  }

  @Test("should start Home on the chosen zone's day across the date line")
  func startsOnTheZonesDay() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = model(world)
    model.draft.timeZone = "Pacific/Kiritimati"
    walk(model)

    #expect(await model.finish())

    #expect(try await world.home()?.record.createdOn == TestClock.day(1), "noon in UTC is two in the morning of the next day at UTC+14")
  }

  @Test("should open on the welcome, walk the three steps, and come back to the welcome from the first")
  func walksTheSteps() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = OnboardingModel(context: world.context)
    #expect(model.isWelcoming && model.step == .basics)
    model.start()
    #expect(!model.isWelcoming && model.previous == nil)

    walk(model)
    #expect(model.step == .ready && model.next == nil)
    model.back()
    #expect(model.step == .budget)
    model.back()
    #expect(model.step == .basics && !model.isWelcoming)
    model.back()
    #expect(model.isWelcoming && model.step == .basics)
  }

  @Test("should hold the limit until it is an amount above zero, without calling a half-typed one wrong")
  func holdsTheLimit() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = model(world)
    model.advance()
    #expect(model.step == .budget)
    model.setBudgetText("12.5.0")
    #expect(model.shownProblem == nil)
    model.advance()
    #expect(model.step == .budget && model.shownProblem == .budgetAmount(.repeatedDecimalSeparator))
    model.setBudgetText("0")
    #expect(model.shownProblem == nil)
    model.advance()
    #expect(model.shownProblem == .budgetZero)
    #expect(await model.finish() == false, "finish is only offered on the last step")
    model.setBudgetText("12.50")
    model.advance()
    #expect(model.step == .ready)

    model.draft.budgetText = "abc"
    #expect(await model.finish() == false, "a step with a problem holds the write")
    #expect(try await world.record() == nil)
  }

  @Test("should hold the last step while sync brings another device's data or waits for its key")
  func waitsForSync() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = model(world)
    walk(model)
    let held: [(SyncStatus, OnboardingSyncHold)] = [
      (.syncing, .arriving), (.attentionNeeded(.awaitingKey), .awaitingKey), (.attentionNeeded(.keysMissing(replicas: [])), .awaitingKey),
      (.attentionNeeded(.writingKeyMissing), .awaitingKey),
    ]
    for (status, hold) in held {
      model.syncStatus = status
      #expect(model.syncHold == hold)
      #expect(await model.finish() == false)
    }
    #expect(try await world.record() == nil)

    model.syncStatus = .attentionNeeded(.quotaFull)
    #expect(model.syncHold == nil, "a problem that brings no other device's data does not hold")
    model.syncStatus = .upToDate
    #expect(await model.finish())
    #expect(try await world.record() != nil)
  }

  @Test("should write nothing and give way when the vault was set up meanwhile")
  func givesWayToSyncedData() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let model = model(world)
    model.setBudgetText("100")
    walk(model)
    try await world.createSettings("EUR", zone: "UTC")
    let before = try await world.record()

    #expect(await model.finish())

    #expect(try await world.homeBudget() == nil)
    #expect(try await world.record() == before)
    #expect(model.failure == nil)
  }

  @Test("should say why setup failed, and write nothing")
  func showsAFailure() async throws {
    let farFuture = Flag()
    let clock = TestClock(day: 0, minute: 720)
    let broken = AccrueClock(now: { farFuture.isSet ? Date(timeIntervalSince1970: 1e12) : clock.now() }, deviceZone: { TestClock.utc })
    let world = try await SettingsWorld(currency: nil, clock: broken)
    defer { world.stop() }
    let model = model(world)
    walk(model)
    farFuture.set()

    #expect(await model.finish() == false)

    #expect(model.failure != nil)
    #expect(try await world.record() == nil)
    #expect(try await world.homeBudget() == nil)
  }

  @Test("should roll the whole write back when Home's limit is refused after the settings were written")
  func rollsBack() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let march = try #require(LocalDate(isoString: "2026-03-01"))
    let home = BudgetRecord(
      id: HomeBudget.id, currency: MoneyFixture.euro, limitMinor: 10_000, period: .monthly, stagedLimit: StagedAmount(amountMinor: 20_000, from: march),
      createdOn: TestClock.day(-40))
    _ = try await world.context.writer.write { _, transaction in try home.create(in: &transaction) }
    let model = model(world)
    model.draft.currency = MoneyFixture.euro
    model.setBudgetText("300")
    walk(model)

    #expect(await model.finish() == false)

    #expect(model.failure != nil, "this month's limit already changed, so a raise is refused")
    #expect(try await world.record() == nil)
    #expect(try await world.homeBudget() == home)
  }
}

@MainActor
@Suite("OnboardingGate", TestTimeLimit.standard)
struct OnboardingGateTests {
  @Test("should ask to set up an empty vault")
  func asksForAnEmptyVault() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    #expect(try await world.gate().state == .needed)
  }

  @Test("should skip onboarding for a vault with settings")
  func skipsWithSettings() async throws {
    let world = try await SettingsWorld(zone: nil)
    defer { world.stop() }
    #expect(try await world.gate().state == .done)
  }

  @Test("should give way once another device's data arrives, and stay out of the way")
  func givesWayToArrivingData() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let gate = try await world.gate()
    #expect(gate.state == .needed)

    try await world.createSettings("EUR")

    try await until("the app") { gate.state == .done }
    await gate.run(store: world.context.store)
    #expect(gate.state == .done, "a vault is never sent back to onboarding")
  }

  @Test("should show the app once onboarding finishes")
  func opensAfterOnboarding() async throws {
    let world = try await SettingsWorld(currency: nil)
    defer { world.stop() }
    let gate = try await world.gate()
    let model = OnboardingModel(context: world.context)
    model.start()
    while model.next != nil { model.advance() }

    #expect(await model.finish())

    try await until("the app") { gate.state == .done }
  }

  @Test("should remember on this device that the owner was welcomed")
  func remembersTheWelcome() {
    let scratch = ScratchDefaults()
    let record = AccrueWelcomeRecord(defaults: scratch.defaults)
    #expect(!record.isSeen)
    record.markSeen()
    #expect(AccrueWelcomeRecord(defaults: scratch.defaults).isSeen)
    #expect(AccrueDeviceDefaults(defaults: scratch.defaults).forget() == [AccrueWelcomeRecord.key], "deleting the vault welcomes the owner again")
  }
}

extension SettingsWorld {
  func home() async throws -> LiveBudget? {
    try await context.store.read { transaction in try Budgets.live(in: transaction).home }
  }
}
