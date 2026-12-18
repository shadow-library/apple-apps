import Foundation
import ShadowCore
import ShadowStore

public enum InsightSuggestionKind: String, CaseIterable, Hashable, Sendable {
  case adjustBudget = "adjust_budget"
  case reviewSubscription = "review_subscription"
  case adjustGoal = "adjust_goal"
  case reviewCategory = "review_category"
}

/// An offer the owner may act on themselves; nothing applies it. `target` is the id of the budget, subscription or goal, or the category's key.
public struct InsightSuggestion: Sendable, Hashable, StoredValue {
  public let kind: StoredChoice<InsightSuggestionKind>
  public let target: String
  public let text: String

  public init(kind: StoredChoice<InsightSuggestionKind>, target: String, text: String) {
    self.kind = kind
    self.target = target
    self.text = text
  }

  init(_ draft: DraftSuggestion) {
    self.init(kind: StoredChoice(rawValue: draft.kind), target: draft.target, text: draft.text)
  }

  public init?(stored: JSONValue) {
    guard
      let suggestion = MemberReader<InsightSuggestionMember>.nested(
        stored,
        { reader throws(AccrueUnreadable) in InsightSuggestion(kind: try reader.required(.kind), target: try reader.required(.target), text: try reader.required(.text)) })
    else { return nil }
    self = suggestion
  }

  public var stored: JSONValue {
    var members = RecordMembers<InsightSuggestionMember>()
    members.put(.kind, kind)
    members.put(.target, target)
    members.put(.text, text)
    return members.json
  }
}

public struct InsightRecord: IdentifiedRecord, RemovableAccrueRecord {
  public static let kind = AccrueKind.insight
  public static let idDomain = "com.shadow.library.accruecore.insight"

  public let id: UUID
  public var job: String
  public var question: String
  public var answer: String
  public var patterns: [String]
  public var suggestions: [InsightSuggestion]
  public var limitationNote: String?
  public var citations: [StoredChoice<InsightReadClass>]
  public var model: String
  public var promptVersion: String
  public var createdMillis: Int64

  public init(
    id: UUID, job: String, question: String, answer: String, patterns: [String], suggestions: [InsightSuggestion], limitationNote: String?,
    citations: [StoredChoice<InsightReadClass>], model: String, promptVersion: String, createdMillis: Int64
  ) {
    self.id = id
    self.job = job
    self.question = question
    self.answer = answer
    self.patterns = patterns
    self.suggestions = suggestions
    self.limitationNote = limitationNote
    self.citations = citations
    self.model = model
    self.promptVersion = promptVersion
    self.createdMillis = createdMillis
  }

  public init(id: UUID, reading reader: MemberReader<InsightField>) throws(AccrueUnreadable) {
    self.init(
      id: id, job: try reader.required(.job), question: try reader.required(.question), answer: try reader.required(.answer), patterns: try reader.required(.patterns),
      suggestions: try reader.required(.suggestions), limitationNote: try reader.optional(.limitationNote), citations: try reader.required(.citations),
      model: try reader.required(.model), promptVersion: try reader.required(.promptVersion), createdMillis: try reader.required(.createdMillis))
  }

  public static func id(forJob job: EntityRef) -> UUID {
    derivedID(idDomain, job.key.rawValue)
  }

  public var members: RecordMembers<InsightField> {
    var members = RecordMembers<InsightField>()
    members.put(.job, job)
    members.put(.question, question)
    members.put(.answer, answer)
    members.put(.patterns, patterns)
    members.put(.suggestions, suggestions)
    members.put(.limitationNote, limitationNote)
    members.put(.citations, citations)
    members.put(.model, model)
    members.put(.promptVersion, promptVersion)
    members.put(.createdMillis, createdMillis)
    return members
  }
}

public struct InsightScheduleRecord: NaturalKeyRecord {
  public static let kind = AccrueKind.insightSchedule
  public static let defaultMinuteOfDay = 120

  public var question: String
  public var active: Bool
  public var minuteOfDay: Int
  public var setOn: LocalDate
  public var setAtMinute: Int

  public init(question: String, active: Bool = true, minuteOfDay: Int = InsightScheduleRecord.defaultMinuteOfDay, setAt local: ZonedFields) {
    self.init(question: question, active: active, minuteOfDay: minuteOfDay, setOn: local.date, setAtMinute: local.minuteOfDay)
  }

  init(question: String, active: Bool, minuteOfDay: Int, setOn: LocalDate, setAtMinute: Int) {
    self.question = question
    self.active = active
    self.minuteOfDay = minuteOfDay
    self.setOn = setOn
    self.setAtMinute = setAtMinute
  }

  public init(key: AccrueKey, reading reader: MemberReader<InsightScheduleField>) throws(AccrueUnreadable) {
    guard case .insightSchedule = key else { throw .identity(key.ref) }
    self.init(
      question: try reader.required(.question), active: try reader.required(.active), minuteOfDay: try reader.required(.minuteOfDay), setOn: try reader.required(.setOn),
      setAtMinute: try reader.required(.setAtMinute))
  }

  public var key: AccrueKey { .insightSchedule }

  public var members: RecordMembers<InsightScheduleField> {
    var members = RecordMembers<InsightScheduleField>()
    members.put(.question, question)
    members.put(.active, active)
    members.put(.minuteOfDay, minuteOfDay)
    members.put(.setOn, setOn)
    members.put(.setAtMinute, setAtMinute)
    return members
  }
}
