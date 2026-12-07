import Foundation
import OSLog
import ShadowAI
import ShadowCore
import ShadowText

struct ChapterCallSource: Sendable, Equatable {
  let novel: UUID
  let chapter: Int
  let role: ChapterRole
  let plan: ChapterPlanContent?
  let isolated: Bool
  let raised: Bool

  init(novel: UUID, chapter: Int, role: ChapterRole, plan: ChapterPlanContent?, isolated: Bool, raised: Bool = false) {
    self.novel = novel
    self.chapter = chapter
    self.role = role
    self.plan = plan
    self.isolated = isolated
    self.raised = raised
  }
}

struct ChapterCallRoute: Sendable, Equatable {
  let novel: UUID
  let chapter: Int
  let role: ChapterRole
  let contentMode: ModelContentMode
  let containment: ChapterContainment?

  fileprivate init(novel: UUID, chapter: Int, role: ChapterRole, contentMode: ModelContentMode, containment: ChapterContainment?) {
    self.novel = novel
    self.chapter = chapter
    self.role = role
    self.contentMode = contentMode
    self.containment = containment
  }

  var task: ModelTask { role.modelTask }
}

struct ChapterTextResult: Sendable, Equatable {
  let text: String
  let callIDs: [UUID]
}

enum ChapterCallRouter {
  static let logger = Logger(category: "chapter.route")

  static func route(_ source: ChapterCallSource, unrestrictedAvailable: Bool = UnrestrictedWriting.isAvailable) throws(ChapterCallError) -> ChapterCallRoute {
    let planMode: ModelContentMode?
    switch source.plan?.contentMode {
    case nil: planMode = nil
    case .known(let mode)?: planMode = mode.modelContentMode
    case .unknown(let raw)?: throw .unknownContentMode(raw)
    }
    let chapterMode = chapterContentMode(ChapterModeSource(planMode: planMode, isolated: source.isolated))
    let mode = source.raised ? .unrestricted : chapterMode
    guard mode == .standard || unrestrictedAvailable else {
      logger.notice("Refused an unrestricted chapter call role=\(source.role.rawValue, privacy: .public) chapter=\(source.chapter, privacy: .public) code=AI_024")
      throw .unrestrictedUnavailable
    }
    return ChapterCallRoute(
      novel: source.novel, chapter: source.chapter, role: source.role, contentMode: mode, containment: chapterContainment(mode: mode, raised: source.raised))
  }
}

extension ChapterCallRoute {
  private func taskCall(pace: Pace, thinksDeeper: Bool = false, consent: AIConsentRequirement) -> TaskCall {
    TaskCall(task: task, pace: pace, thinksDeeper: thinksDeeper, contentMode: contentMode, consent: consent)
  }

  /// The routed call holds the chapter's mode, and an unrestricted one carries the route-owned hard-line guard (E05) that screens every request it sends.
  private func prepare(_ router: TaskRouter, pace: Pace, thinksDeeper: Bool = false, consent: AIConsentRequirement) async throws(ChapterCallError) -> RoutedCall {
    let call: RoutedCall
    do {
      call = try await router.prepare(taskCall(pace: pace, thinksDeeper: thinksDeeper, consent: consent))
    } catch {
      throw .routing(error)
    }
    guard call.route.contentMode == contentMode, contentMode == .standard || call.requestGuard != nil else { throw .routeMismatch(call.route.contentMode) }
    return call
  }

  func screenInputs(_ input: OrderedJSONObject, sections: [ContextSection] = [], lexicon: HardLineLexicon) throws(ChapterCallError) {
    guard contentMode == .unrestricted, let hit = screenTexts(sectionScreens(sections) + inputScreens(input), lexicon: lexicon) else { return }
    throw refused(hit)
  }

  func screenOutput(_ json: Data, lexicon: HardLineLexicon) throws(ChapterCallError) {
    guard contentMode == .unrestricted else { return }
    let text = String(decoding: json, as: UTF8.self)
    let output = (try? OrderedJSON(parsing: text)) ?? .string(text)
    guard let hit = screenTexts(outputScreens(output, role: role.aiRole), lexicon: lexicon) else { return }
    throw refused(hit)
  }

  /// The only way a chapter call is sent: screens the inputs, routes, sends and screens the result, so what returns may be saved. Callers save or checkpoint
  /// only the returned result and never render the deltas of an unrestricted call, which the result screen has not yet passed.
  func run(
    _ router: TaskRouter, pace: Pace, thinksDeeper: Bool = false, consent: AIConsentRequirement, screening input: OrderedJSONObject, sections: [ContextSection] = [],
    lexicon: HardLineLexicon, request: (RoutedCall) -> ModelRequest, name: String, schema: JSONValue, review: StructuredReview = .none,
    observer: (StructuredStreamEvent) -> Void = { _ in }
  ) async throws(ChapterCallFailure) -> StructuredResult {
    let call: RoutedCall
    do throws(ChapterCallError) {
      try screenInputs(input, sections: sections, lexicon: lexicon)
      call = try await prepare(router, pace: pace, thinksDeeper: thinksDeeper, consent: consent)
    } catch {
      throw ChapterCallFailure(error: error, callIDs: [])
    }
    let result: StructuredResult
    do throws(StructuredStreamFailure) {
      result = try await call.streamStructured(request(call), name: name, schema: schema, review: review, observer: observer)
    } catch {
      throw ChapterCallFailure(error: error.error.hardLineHit.map(refused) ?? .model(error.error), callIDs: error.callIDs)
    }
    do throws(ChapterCallError) {
      try screenOutput(result.json, lexicon: lexicon)
    } catch {
      throw ChapterCallFailure(error: error, callIDs: result.callIDs)
    }
    return result
  }

  func runText(
    _ router: TaskRouter, pace: Pace, thinksDeeper: Bool = false, consent: AIConsentRequirement, screening input: OrderedJSONObject, sections: [ContextSection] = [],
    lexicon: HardLineLexicon, request: (RoutedCall) -> ModelRequest
  ) async throws(ChapterCallFailure) -> ChapterTextResult {
    let call: RoutedCall
    do throws(ChapterCallError) {
      try screenInputs(input, sections: sections, lexicon: lexicon)
      call = try await prepare(router, pace: pace, thinksDeeper: thinksDeeper, consent: consent)
    } catch {
      throw ChapterCallFailure(error: error, callIDs: [])
    }
    let response: ModelResponse
    do throws(ModelError) {
      response = try await call.provider.stream(request(call)).collect()
    } catch {
      await call.settled()
      throw ChapterCallFailure(error: error.hardLineHit.map(refused) ?? .model(.model(error, responses: [])), callIDs: call.callIDs)
    }
    await call.settled()
    do throws(ChapterCallError) {
      try screenOutput(Data(response.text.utf8), lexicon: lexicon)
    } catch {
      throw ChapterCallFailure(error: error, callIDs: call.callIDs)
    }
    return ChapterTextResult(text: response.text, callIDs: call.callIDs)
  }

  func contained(_ content: DraftContent, revising previous: DraftContent? = nil) -> DraftContent {
    var contained = content
    if let previous, previous.isolated || containment == nil {
      contained.generator = previous.generator
      contained.isolated = previous.isolated
      return contained
    }
    contained.generator = .known(containment == nil ? .standard : .unrestricted)
    contained.isolated = containment != nil
    return contained
  }

  private func refused(_ hit: HardLineHit) -> ChapterCallError {
    ChapterCallRouter.logger.notice(
      "The hard line refused a chapter call role=\(role.rawValue, privacy: .public) chapter=\(chapter, privacy: .public) rule=\(hit.rule.rawValue, privacy: .public) source=\(hit.source, privacy: .private)"
    )
    return .hardLine(hit)
  }
}
