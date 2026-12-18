import Foundation
import ShadowAI
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore
@testable import ShadowJobs

@Suite("Insight engine", TestTimeLimit.standard)
struct InsightEngineTests {
  private static let night = InsightHarness.day("2026-11-21")
  private static let afterTwo = ZonedFields(date: night, minuteOfDay: 130, second: 0)
  private static let question = "why do I spend so much on Fridays?"
  private static let setBeforeTwo = ZonedFields(date: night, minuteOfDay: 60, second: 0)

  private func scheduled(_ harness: InsightHarness, question: String = question, at local: ZonedFields = setBeforeTwo) async throws {
    try await harness.store.write { transaction in try InsightSchedules.set(InsightScheduleRecord(question: question, setAt: local), in: &transaction) }
  }

  private func settled(_ due: InsightDue) async throws -> AttemptResult {
    let handle = try #require(due.handle, "expected a started attempt, got \(due.label)")
    return await handle.result
  }

  @Test func shouldWaitForTheCallConsentBeforeRequestingTheNightlyJob() async throws {
    let harness = try InsightHarness()
    try await scheduled(harness)
    let due = try await harness.engine.runDue(at: Self.afterTwo)
    guard case .waitingForConsent(let request) = due else { throw AccrueFixtureError(description: "expected to wait, got \(due.label)") }
    #expect(request.dataClass == InsightConsent.call.dataClass)
    #expect(request.host == InsightHarness.host)
    let jobs = try await harness.store.read { transaction in try transaction.states(ofKind: JobSchema.jobKind, scope: .vault).count }
    #expect(jobs == 0)
    #expect(harness.provider.requests.isEmpty)
  }

  @Test func shouldRunTheNightOnceKeepOnlySuggestionsAboutTheOwnersMoney() async throws {
    let harness = try InsightHarness()
    try await harness.seed()
    try await harness.grant()
    try await scheduled(harness)
    let trip = InsightHarness.trip.lowercasedString
    harness.provider.enqueueReply(
      InsightHarness.reply(suggestions: [
        ["kind": "adjust_budget", "targetId": trip, "text": "Lower the trip's limit by EUR 50."],
        ["kind": "transfer_money", "targetId": trip, "text": "Move EUR 100 into savings."],
        ["kind": "adjust_goal", "targetId": trip, "text": "A trip is no goal."],
        ["kind": "review_subscription", "targetId": "0190f3a0-0000-7000-8000-0000000000ff", "text": "Cancel it."],
      ]))

    #expect(try await settled(try await harness.engine.runDue(at: Self.afterTwo)) == .settled(.succeeded))
    let results = try await harness.results()
    let result = try #require(results.first)
    #expect(results.count == 1)
    #expect(result.question == Self.question)
    #expect(result.suggestions == [InsightSuggestion(kind: .known(.adjustBudget), target: trip, text: "Lower the trip's limit by EUR 50.")])
    #expect(result.citations == InsightReadClass.allCases.map(StoredChoice.known))

    let key = try InsightJobAddress.key(.scheduled, target: .night(Self.night))
    #expect(key.target == "date:2026-11-21")
    let snapshot = try #require(try await harness.snapshot(key.ref))
    #expect(snapshot.job.request.origin == ["source": "scheduled", "date": "2026-11-21"])
    #expect(snapshot.job.request.payload == ["question": .string(Self.question)])
    #expect(snapshot.attempts.first?.calls.count == 1)

    let again = try await harness.engine.runDue(at: ZonedFields(date: Self.night, minuteOfDay: 900, second: 0))
    #expect(again.label == "succeeded")
    #expect(harness.provider.requests.count == 1)
  }

  @Test func shouldFailABlockedAnswerForGoodAndStoreNothing() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness)
    harness.provider.enqueueReply(InsightHarness.reply(answer: "You are reckless on Fridays."))
    let result = try await settled(try await harness.engine.runDue(at: Self.afterTwo))
    guard case .settled(.failed(let failure)) = result else { throw AccrueFixtureError(description: "expected a failure, got \(result)") }
    #expect(failure.code == "insight.guardrail_blocked")
    #expect(failure.message.contains("identity_assertion"))
    #expect(!failure.message.contains("reckless"))
    #expect(try await harness.results().isEmpty)
    #expect(try await harness.engine.runDue(at: Self.afterTwo).label == "failed:insight.guardrail_blocked")
    #expect(harness.provider.requests.count == 1)
  }

  @Test func shouldStoreTheCrisisHandoffInPlaceOfTheAnswerWithoutMarkingIt() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness, question: "I want to die when I see my balance, what should I change?")
    harness.provider.enqueueReply(InsightHarness.reply(suggestions: [["kind": "adjust_goal", "targetId": "x", "text": "Move it."]], note: "Thin data."))
    #expect(try await settled(try await harness.engine.runDue(at: Self.afterTwo)) == .settled(.succeeded))
    let result = try #require(try await harness.results().first)
    #expect(result.answer == InsightGuardrails.crisisResponseAnswer)
    #expect(result.patterns.isEmpty)
    #expect(result.suggestions.isEmpty)
    #expect(result.limitationNote == nil)
    let fields = try await harness.store.read { transaction in
      try transaction.states(ofKind: AccrueKind.insight.entityKind, scope: .vault).first.map { item -> [String] in
        guard case .record(let record) = item.state else { return [] }
        return record.fields.keys.map(\.value)
      }
    }
    #expect(Set(try #require(fields)) == Set(InsightField.allCases.map(\.rawValue) + ["removed"]).subtracting(["limitation_note"]))
  }

  @Test func shouldNotRetryARefusal() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness)
    harness.provider.enqueueReply("", stop: .refusal(category: nil))
    let result = try await settled(try await harness.engine.runDue(at: Self.afterTwo))
    guard case .settled(.failed(let failure)) = result else { throw AccrueFixtureError(description: "expected a failure, got \(result)") }
    #expect(failure.code == "insight.refused")
    #expect(try await harness.engine.runDue(at: Self.afterTwo).label == "failed:insight.refused")
  }

  @Test func shouldRetryAnAnswerOffTheContractUpToTheAttemptLimit() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness)
    for attempt in 1...InsightEngine.maximumAttempts {
      harness.provider.enqueueReply(#"{"patterns":[]}"#)
      harness.provider.enqueueReply("still no JSON here")
      let result = try await settled(try await harness.engine.runDue(at: Self.afterTwo))
      guard case .settled(.failed(let failure)) = result else { throw AccrueFixtureError(description: "attempt \(attempt): \(result)") }
      #expect(failure.code == "insight.unusable_answer")
    }
    #expect(try await harness.engine.runDue(at: Self.afterTwo).label == "failed:insight.unusable_answer")
    #expect(harness.provider.requests.count == 2 * InsightEngine.maximumAttempts)
  }

  @Test func shouldAnswerAnAdHocQuestionAndRefuseAQuestionOutOfLength() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    harness.provider.enqueueReply(InsightHarness.reply())
    let id = AccrueStoreFixture.uniqueID(77)
    #expect(try await settled(try await harness.engine.ask("how was my week?", id: id)) == .settled(.succeeded))
    #expect(try await harness.engine.ask("how was my week?", id: id).label == "succeeded")
    let key = try InsightJobAddress.key(.adhoc, target: .question(id))
    #expect(try await harness.snapshot(key.ref)?.job.request.origin == ["source": "adhoc", "question": .string(id.lowercasedString)])
    await #expect(throws: InsightError.self) { _ = try await harness.engine.ask("", id: AccrueStoreFixture.uniqueID(78)) }
    await #expect(throws: InsightError.self) { _ = try await harness.engine.ask(String(repeating: "é", count: 2001), id: AccrueStoreFixture.uniqueID(79)) }
    #expect(try await harness.engine.ask(String(repeating: "😀", count: 2000), id: AccrueStoreFixture.uniqueID(80)).label == "started")
  }

  @Test func shouldPickTheLatestNightWhoseMinuteHasPassed() throws {
    let schedule = InsightScheduleRecord(question: Self.question, minuteOfDay: 120, setAt: ZonedFields(date: Self.night.adding(days: -3) ?? Self.night, minuteOfDay: 0, second: 0))
    #expect(InsightSchedules.dueNight(of: schedule, at: ZonedFields(date: Self.night, minuteOfDay: 120, second: 0)) == Self.night)
    #expect(InsightSchedules.dueNight(of: schedule, at: ZonedFields(date: Self.night, minuteOfDay: 119, second: 59)) == Self.night.adding(days: -1))
    var paused = schedule
    paused.active = false
    #expect(InsightSchedules.dueNight(of: paused, at: Self.afterTwo) == nil)
  }

  @Test func shouldNeverRunANightWhoseMinuteHadPassedWhenTheScheduleWasSet() throws {
    let lateInTheDay = InsightScheduleRecord(question: Self.question, minuteOfDay: 120, setAt: ZonedFields(date: Self.night, minuteOfDay: 900, second: 0))
    #expect(InsightSchedules.dueNight(of: lateInTheDay, at: ZonedFields(date: Self.night, minuteOfDay: 960, second: 0)) == nil)
    #expect(InsightSchedules.dueNight(of: lateInTheDay, at: ZonedFields(date: Self.night.adding(days: 1) ?? Self.night, minuteOfDay: 119, second: 0)) == nil)
    #expect(InsightSchedules.dueNight(of: lateInTheDay, at: ZonedFields(date: Self.night.adding(days: 1) ?? Self.night, minuteOfDay: 120, second: 0)) == Self.night.adding(days: 1))
    let early = InsightScheduleRecord(question: Self.question, minuteOfDay: 120, setAt: ZonedFields(date: Self.night, minuteOfDay: 120, second: 0))
    #expect(InsightSchedules.dueNight(of: early, at: ZonedFields(date: Self.night, minuteOfDay: 120, second: 0)) == Self.night)
  }

  @Test func shouldRunNothingWhenTheScheduleIsSetAfterTonightsMinute() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness, at: ZonedFields(date: Self.night, minuteOfDay: 900, second: 0))
    #expect(try await harness.engine.runDue(at: ZonedFields(date: Self.night, minuteOfDay: 901, second: 0)).label == "notScheduled")
    harness.provider.enqueueReply(InsightHarness.reply())
    let tomorrow = ZonedFields(date: Self.night.adding(days: 1) ?? Self.night, minuteOfDay: 125, second: 0)
    #expect(try await settled(try await harness.engine.runDue(at: tomorrow)) == .settled(.succeeded))
    #expect(harness.provider.requests.count == 1)
  }

  @Test func shouldWaitForTheSpendCapWithoutSpendingAnAttempt() async throws {
    let harness = try InsightHarness(limits: SpendLimits(daily: .zero))
    try await harness.grant()
    try await scheduled(harness)
    #expect(try await harness.engine.runDue(at: Self.afterTwo).label == "waitingForSpend")
    #expect(try await harness.engine.ask("how was my week?", id: AccrueStoreFixture.uniqueID(90)).label == "waitingForSpend")
    let jobs = try await harness.store.read { transaction in try transaction.states(ofKind: JobSchema.jobKind, scope: .vault).count }
    #expect(jobs == 0)
    #expect(harness.provider.requests.isEmpty)
  }

  @Test func shouldWaitForTheCallConsentBeforeAnsweringAnAdHocQuestion() async throws {
    let harness = try InsightHarness()
    #expect(try await harness.engine.ask("how was my week?", id: AccrueStoreFixture.uniqueID(91)).label == "waitingForConsent")
    #expect(harness.provider.requests.isEmpty)
  }

  @Test func shouldRetryARoutingHoldWithoutCountingItTowardsTheLimit() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness)
    let standing = InsightHarness.router(InsightHarness.origin, provider: harness.provider, store: harness.store)
    let unconsented = InsightHarness.router(InsightHarness.otherOrigin, provider: harness.provider, store: harness.store)
    for attempt in 1...(InsightEngine.maximumAttempts + 1) {
      harness.routers.enqueue([standing, unconsented])
      let result = try await settled(try await harness.engine.runDue(at: Self.afterTwo))
      guard case .settled(.failed(let failure)) = result else { throw AccrueFixtureError(description: "attempt \(attempt): \(result)") }
      #expect(failure.code == "routing.consent_required")
    }
    harness.provider.enqueueReply(InsightHarness.reply())
    #expect(try await settled(try await harness.engine.runDue(at: Self.afterTwo)) == .settled(.succeeded))
    #expect(harness.provider.requests.count == 1)
    #expect(try await harness.results().count == 1)
  }

  @Test func shouldEndAnAttemptWithoutACallWhenItsResultIsAlreadyStored() async throws {
    let harness = try InsightHarness()
    try await harness.grant()
    try await scheduled(harness)
    let job = try InsightJobAddress.key(.scheduled, target: .night(Self.night)).ref
    let stored = InsightRecord(
      id: InsightRecord.id(forJob: job), job: job.key.rawValue, question: Self.question, answer: "Stored before the crash.", patterns: [], suggestions: [],
      limitationNote: nil, citations: [.known(.expenses)], model: "model", promptVersion: InsightPrompt.version, createdMillis: 1)
    try await harness.store.write { transaction in try stored.create(in: &transaction) }
    #expect(try await settled(try await harness.engine.runDue(at: Self.afterTwo)) == .settled(.succeeded))
    #expect(harness.provider.requests.isEmpty)
    #expect(try await harness.results().map(\.answer) == ["Stored before the crash."])
  }

  @Test func shouldResumeAnAttemptKilledAfterStoringItsResultWithoutAnotherCall() async throws {
    let harness = try InsightHarness(faults: crashing(once: .beforeCommit(step: 0)))
    try await harness.grant()
    try await scheduled(harness)
    harness.provider.enqueueReply(InsightHarness.reply())
    #expect(try await settled(try await harness.engine.runDue(at: Self.afterTwo)) == .interrupted)
    let resumed = try await harness.relaunched().resumeInterrupted()
    #expect(resumed.count == 1)
    for handle in resumed { #expect(await handle.result == .settled(.succeeded)) }
    #expect(harness.provider.requests.count == 1)
    #expect(try await harness.results().count == 1)
  }

  @Test func shouldResumeAnAttemptKilledDuringItsCallToExactlyOneResult() async throws {
    let harness = try InsightHarness(faults: crashing(once: .call(step: 0)))
    try await harness.grant()
    try await scheduled(harness)
    harness.provider.enqueueReply(InsightHarness.reply(answer: "First answer."))
    harness.provider.enqueueReply(InsightHarness.reply(answer: "Second answer."))
    #expect(try await settled(try await harness.engine.runDue(at: Self.afterTwo)) == .interrupted)
    let resumed = try await harness.relaunched().resumeInterrupted()
    for handle in resumed { #expect(await handle.result == .settled(.succeeded)) }
    #expect(resumed.count == 1)
    let results = try await harness.results()
    #expect(results.count == 1)
    #expect(results.first?.answer == "Second answer." || results.first?.answer == "First answer.")
    #expect((1...2).contains(harness.provider.requests.count))
  }

  @Test func shouldReadOnlyKeysTheAddressWrites() throws {
    let night = try InsightJobAddress.key(.scheduled, target: .night(Self.night))
    #expect(InsightJobAddress.kind(of: night) == .scheduled)
    #expect(InsightJobAddress.target(of: night) == .night(Self.night))
    #expect(night.scope == InsightJobAddress.scope && night.fingerprint == InsightPrompt.version)
    for target in ["date:2026-02-30", "date:2026-11-21 ", "question:0190F3A0-0000-7000-8000-0000000000C1", "chapter:3"] {
      #expect(InsightJobAddress.target(of: try JobKey(scope: InsightJobAddress.scope, kind: "insight_scheduled", target: target, fingerprint: "v1", run: 1)) == nil)
    }
    #expect(InsightJobAddress.kind(of: try JobKey(scope: "other", kind: "insight_scheduled", target: "date:2026-11-21", fingerprint: "v1", run: 1)) == nil)
  }

  @Test func shouldReplaceTheStandingQuestionAndRefuseAMinuteOutsideTheDay() async throws {
    let harness = try InsightHarness()
    try await scheduled(harness)
    try await scheduled(harness, question: "what changed this month?")
    let stored = try await harness.store.read { transaction in try InsightScheduleRecord.read(key: .insightSchedule, in: transaction).entry?.record }
    #expect(stored == InsightScheduleRecord(question: "what changed this month?", setAt: Self.setBeforeTwo))
    for minute in [-1, 1440] {
      do {
        try await harness.store.write { transaction in
          try InsightSchedules.set(InsightScheduleRecord(question: Self.question, minuteOfDay: minute, setAt: Self.setBeforeTwo), in: &transaction)
        }
        Issue.record("minute \(minute) was accepted")
      } catch {
        #expect(InsightError.converting(error).code == "insight.schedule_minute_out_of_range")
      }
    }
  }
}
