import Foundation
import OSLog
import ShadowAI
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowText

struct InsightServices: Sendable {
  let store: VaultStore
  let assembler: InsightAssembler
  let router: InsightEngine.RouterSource
  let pace: Pace
  let now: @Sendable () -> LeaseInstant
}

/// What one model call returned, with what the assembly showed it, ready for the guardrails.
struct InsightCallResult: Sendable {
  let draft: InsightDraft
  let assembly: InsightAssembly
  let model: String
}

/// The only way an insight reaches a model: routed (consent and the spend cap), with every request ledgered on the attempt.
struct InsightStepContext: Sendable {
  let attempt: AttemptStepContext
  let services: InsightServices

  func call(question: String, today: LocalDate) async throws(InsightError) -> InsightCallResult {
    let call: RoutedCall
    do {
      call = try await services.router().prepare(TaskCall(task: .chat, pace: services.pace, consent: InsightConsent.call))
    } catch {
      throw .routing(error)
    }
    let assembly = try await services.assembler.assemble(question: question, today: today)
    let request = call.request(
      system: [ContextSegment(text: InsightPrompt.system, endsStablePrefix: true)], messages: [.user(InsightPrompt.user(question: question, context: assembly.context))])
    let hook: ModelCallBeginHook = { [attempt] id, transaction in try attempt.recordCall(id, in: &transaction) }
    let outcome = await ModelCallHooks.$begin.withValue(hook) { () async -> Result<StructuredResult, StructuredError> in
      do throws(StructuredError) {
        return .success(try await call.structured(request, name: InsightPrompt.schemaName, schema: InsightPrompt.schema))
      } catch {
        return .failure(error)
      }
    }
    switch outcome {
    case .success(let result):
      let parsed: OrderedJSON
      do {
        parsed = try OrderedJSON(parsing: String(decoding: result.json, as: UTF8.self))
      } catch {
        throw .unusableAnswer
      }
      return InsightCallResult(draft: try InsightDraft(parsing: parsed), assembly: assembly, model: call.route.model)
    case .failure(.refused): throw .refused
    case .failure(.truncated): throw .truncated
    case .failure(.model(let error, _)): throw .model(code: error.code)
    case .failure(.invalid), .failure(.decoding): throw .unusableAnswer
    }
  }
}

struct InsightStep: PipelineStep {
  static let name = "answer"
  static let logger = Logger(category: "accrue.insights")

  let services: InsightServices

  func run(_ input: JSONValue, in context: AttemptStepContext) async throws -> AttemptStepOutput {
    let job = try InsightJob(context.job)
    if try await InsightResults.contains(job: job.ref, in: services.store) { return AttemptStepOutput(state: .null, next: nil) }
    let now = services.now()
    let today = try await day(of: job.target, at: now.millis)
    let result = try await InsightStepContext(attempt: context, services: services).call(question: job.question, today: today)
    let guarded = InsightGuardrails.apply(
      GuardrailInput(question: job.question, targets: result.assembly.targets, draft: result.draft))
    let draft: InsightDraft
    switch guarded {
    case .blocked(let violations):
      Self.logger.notice("An insight was refused by the output guardrails violations=\(violations.map(\.rawValue).joined(separator: ","), privacy: .public)")
      throw InsightError.guardrailBlocked(violations)
    case .passed(let passed), .sanitized(let passed, _), .crisis(let passed):
      draft = passed
    }
    try await InsightResults.store(
      draft, of: job, assembly: result.assembly, model: result.model, at: now.millis, in: services.store)
    return AttemptStepOutput(state: .null, next: nil)
  }
  private func day(of target: InsightJobTarget, at millis: Int64) async throws(InsightError) -> LocalDate {
    if case .night(let date) = target { return date }
    do {
      return try await AccountZone.load(from: services.store).clock(device: .current).localDate(at: millis)
    } catch let error as StoreError {
      throw .converting(error)
    } catch {
      throw .finance(.dateOutOfRange)
    }
  }
}

public enum InsightResults {
  public static func contains(job: EntityRef, in store: VaultStore) async throws(InsightError) -> Bool {
    let id = InsightRecord.id(forJob: job)
    do {
      return try await store.read { transaction in try InsightRecord.read(id: id, in: transaction) != .absent }
    } catch {
      throw .converting(error)
    }
  }

  /// Every readable result, newest first.
  public static func listing(in store: VaultStore) async throws(InsightError) -> [InsightRecord] {
    do {
      return try await store.read { transaction in
        try ReadSources.listing(InsightRecord.self, in: transaction).records.sorted { ($0.createdMillis, $0.id.lowercasedString) > ($1.createdMillis, $1.id.lowercasedString) }
      }
    } catch {
      throw .converting(error)
    }
  }

  static func store(
    _ draft: InsightDraft, of job: InsightJob, assembly: InsightAssembly, model: String, at millis: Int64, in store: VaultStore
  ) async throws(InsightError) {
    let insight = InsightRecord(
      id: InsightRecord.id(forJob: job.ref), job: job.ref.key.rawValue, question: job.question, answer: draft.answer, patterns: draft.patterns,
      suggestions: draft.suggestions.map(InsightSuggestion.init), limitationNote: draft.limitationNote, citations: assembly.dataClasses.map { .known($0) }, model: model,
      promptVersion: InsightPrompt.version, createdMillis: millis)
    do {
      try await store.write { transaction in _ = try insight.create(in: &transaction) }
    } catch {
      throw .converting(error)
    }
  }
}
