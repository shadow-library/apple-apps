import Foundation
import ShadowAI
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowText
import Testing

@testable import AccrueCore

@Suite("Shadow Accrue demo", TestTimeLimit.standard)
struct AccrueDemoTests {
  private static let zone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
  private static let now = Date(timeIntervalSince1970: 1_795_000_000)
  private static let euro = CurrencyCode("EUR")!

  private static let questions: [(text: String, reply: Int)] = [
    ("How was my week?", 0), ("Where did my money go?", 0), ("Which category grew the most?", 0), ("How could I save more?", 1),
    ("What am I saving for right now?", 1), ("Where could I cut down?", 1), ("How do I spend less on food?", 1),
  ]

  private static var today: LocalDate {
    get throws { try DayClock(timeZone: zone).localDate(at: Int64(now.timeIntervalSince1970 * 1000)) }
  }

  private static func seeded() async throws -> VaultStore {
    let store = try AccrueStore.openInMemory(wallClock: { now })
    try await AccrueDemo.seed(store, now: now, zone: zone, currency: euro)
    return store
  }

  @Test("should seed months of money in the home currency and the account's zone, with nothing logged today")
  func shouldSeedMonthsOfMoney() async throws {
    let store = try await Self.seeded()
    let today = try Self.today
    let (book, budgets) = try await store.read { transaction in (try MoneyBook.load(from: transaction), try BudgetBook.load(from: transaction)) }

    #expect(book.expenses.count > 40)
    #expect(book.expenses.allSatisfy { $0.occurredOn < today })
    #expect(book.settings?.defaultCurrency == Self.euro)
    #expect(book.settings?.timeZone == Self.zone.identifier)
    let month = try #require(try MoneyPeriod.make(book, budgets: budgets, range: .month, anchor: nil, today: today))
    let week = try #require(try MoneyPeriod.make(book, budgets: budgets, range: .week, anchor: nil, today: today))
    #expect(month.spend.spentSoFarMinor > 0 || week.spend.spentSoFarMinor > 0)
  }

  @Test("should seed Coffee and Shawarma as the demo's two expense presets in its home currency")
  func shouldSeedTwoExpensePresets() async throws {
    let store = try await Self.seeded()
    let presets = try await store.read { transaction in
      try ExpensePresetRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record).sorted(by: ExpensePresetRecord.precedes)
    }
    let food = try #require(CategoryKey("food"))

    #expect(presets.map(\.name) == ["Coffee", "Shawarma"])
    #expect(presets.map(\.tap) == [.known(.logNow), .known(.asksQuantity)])
    #expect(presets.map(\.unitMinor) == [DemoMoney.coffeeUnitMinor, DemoMoney.shawarmaUnitMinor])
    #expect(presets.allSatisfy { $0.currency == Self.euro && $0.category == food })
  }

  @Test("should leave a vault that is already set up as it is")
  func shouldLeaveASetUpVaultAlone() async throws {
    let store = try AccrueStore.openInMemory()
    #expect(try await !AccrueDemo.isSeeded(store))
    try await MoneyReadsFixture.seed(store, [MoneyReadsFixture.settings()])
    let count = try await store.pendingChanges(limit: Int.max).count

    try await AccrueDemo.seed(store, now: Self.now, zone: Self.zone, currency: Self.euro)

    #expect(try await AccrueDemo.isSeeded(store))
    #expect(try await store.pendingChanges(limit: Int.max).count == count)
  }

  @Test("should script insight replies the insight schema accepts and the guardrails pass whole against the seeded money")
  func shouldScriptInsightRepliesTheSchemaAccepts() async throws {
    let store = try await Self.seeded()
    let assembly = try await InsightAssembler(store: store).assemble(question: "How was my month?", today: try Self.today)
    for reply in AccrueDemo.insightReplies() + AccrueDemo.insightReplies(limitationNote: "Scripted.") {
      let text = CanonicalJSON.encode(reply)
      #expect(StructuredSchema.validate(text, against: InsightPrompt.schema).isEmpty)
      let draft = try InsightDraft(parsing: try OrderedJSON(parsing: String(decoding: text, as: UTF8.self)))
      #expect(!draft.suggestions.isEmpty)
      #expect(InsightGuardrails.apply(GuardrailInput(question: "How was my month?", targets: assembly.targets, draft: draft)) == .passed(draft))
    }
  }

  @Test("should answer the insight schema with valid JSON even without a script")
  func shouldAnswerTheInsightSchemaWithoutAScript() async throws {
    let request = ModelRequest(
      model: DemoModelProvider.model, system: [], messages: [.user("Go.")], maxOutputTokens: 1_000,
      format: .json(name: InsightPrompt.schemaName, schema: InsightPrompt.schema))
    var answer = ""
    for try await event in DemoModelProvider(script: DemoScript(fallback: "Demo"), pace: .zero).stream(request) {
      if case .textDelta(let delta) = event { answer += delta }
    }
    #expect(StructuredSchema.validate(Data(answer.utf8), against: InsightPrompt.schema).isEmpty)
  }

  @Test("should put the saving rules, naming their phrase, before the general rule")
  func shouldPutTheSavingRulesFirst() throws {
    let rules = AccrueDemo.insightRules()
    let saving = rules.prefix(AccrueDemo.savingPhrases.count)

    #expect(rules.count == AccrueDemo.savingPhrases.count + 1)
    #expect(rules.allSatisfy { $0.match.schema == InsightPrompt.schemaName })
    #expect(saving.map(\.match.phrase) == AccrueDemo.savingPhrases)
    #expect(saving.allSatisfy { $0.replies == [.json(AccrueDemo.insightReplies()[1])] })
    #expect(rules.last?.match.phrase == nil && rules.last?.replies == [.json(AccrueDemo.insightReplies()[0])])
  }

  @Test("should use saving phrases that occur nowhere in the prompt around the question")
  func shouldUsePhrasesAbsentFromThePrompt() async throws {
    let store = try await Self.seeded()
    let assembly = try await InsightAssembler(store: store).assemble(question: "Q", today: try Self.today)
    let prompt = "\(InsightPrompt.system)\n\(InsightPrompt.user(question: "Q", context: assembly.context))"
    #expect(prompt.contains("Market Hall"))
    for phrase in AccrueDemo.savingPhrases { #expect(!prompt.localizedCaseInsensitiveContains(phrase), "\(phrase) occurs around every question") }
  }

  @Test("should answer a question about saving with the saving reply and any other from the month", arguments: questions)
  func shouldAnswerAQuestionInTheDemo(question: String, reply: Int) async throws {
    let store = try await Self.seeded()
    try await store.write { transaction in
      try AIConsent.decide(
        .granted, provider: DemoModelProvider.host, dataClass: InsightConsent.call.dataClass, summary: InsightConsent.call.disclosure, atMillis: 1, in: &transaction)
    }
    let demo = DemoModelProvider(script: DemoScript(rules: AccrueDemo.insightRules(), fallback: AccrueDemo.fallback), pace: .zero)
    let router = TaskRouter(
      configuration: TaskRouterConfiguration(provider: .demo), demo: demo, credentials: NoCredentials(), store: store, requestGuard: { _ in nil })
    let engine = InsightEngine(store: store, router: { router }, clock: LeaseClock(trusted: nil, device: { Self.now }))

    guard case .started(let handle) = try await engine.ask(question, id: UUID()) else {
      Issue.record("the question did not start")
      return
    }

    #expect(await handle.result == .settled(.succeeded))
    let result = try #require(try await store.read { transaction in try InsightRecord.listing(in: transaction) }.entries.first?.record)
    #expect(result.answer == AccrueDemo.insightReplies()[reply]["answer"]?.stringValue)
    #expect(result.suggestions.count == 1)
  }
}

private struct NoCredentials: ModelCredentialSource {
  func credential(for provider: ModelProviderKind) async -> ProviderCredential? { nil }
}
