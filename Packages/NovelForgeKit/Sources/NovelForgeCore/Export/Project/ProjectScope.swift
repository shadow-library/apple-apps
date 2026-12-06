import Foundation
import ShadowCore
import ShadowStore

/// Which novel a stored entity belongs to, read from its raw members so an entity this build cannot decode still travels with its novel.
enum ProjectScope {
  private enum Attribution {
    case key
    case naturalKey
    case fieldMember
    case itemMember
    case proposalCard
  }

  private static let member = "novel"

  static func novel(of ref: EntityRef, state: EntityState) -> UUID? {
    switch state {
    case .record(let record): novel(of: ref, fields: values(record.fields), item: nil)
    case .revisioned(let document): novel(of: ref, fields: values(document.fields), item: nil)
    case .appended(let appended): novel(of: ref, fields: nil, item: appended.item)
    case .purged: nil
    }
  }

  private static func values(_ fields: [ExactString: FieldState]) -> [String: JSONValue] {
    Dictionary(fields.map { ($0.key.value, $0.value.value) }) { first, _ in first }
  }

  static func novel(of entity: ImportedEntity) -> UUID? {
    switch entity {
    case .record(let ref, let fields), .revisioned(let ref, let fields, _, _): novel(of: ref, fields: fields, item: nil)
    case .appended(let ref, let item): novel(of: ref, fields: nil, item: item)
    }
  }

  static func novel(of ref: EntityRef, fields: [String: JSONValue]?, item: [String: JSONValue]?) -> UUID? {
    guard let kind = NovelForgeKind(ref.kind) else { return nil }
    switch attribution(of: kind) {
    case .key:
      return novelID(of: ref)
    case .naturalKey:
      guard case .object(let key)? = fields?[CommonField.naturalKey.rawValue] else { return nil }
      return key[member]?.stringValue.flatMap(UUID.init(uuidString:))
    case .fieldMember:
      return fields?[member]?.stringValue.flatMap(UUID.init(uuidString:))
    case .itemMember:
      return item?[member]?.stringValue.flatMap(UUID.init(uuidString:))
    case .proposalCard:
      guard case .object(let card)? = fields?[ProposalField.card.rawValue] else { return nil }
      return card[member]?.stringValue.flatMap(UUID.init(uuidString:))
    }
  }

  private static func attribution(of kind: NovelForgeKind) -> Attribution {
    switch kind {
    case .novel: .key
    case .volume, .milestone, .thread, .mystery, .secret, .entity, .characterKnowledge, .page, .chapterPlan, .draft, .finalChapter, .authorNotes, .image, .proposalChange,
      .reviewRemedy, .finalizeDecision:
      .naturalKey
    case .chatSession: .fieldMember
    case .approval, .notebookEntry, .notebookWithdrawal, .chatMessage, .chatSummary, .chapterReview, .finalizeReview, .refreshReport: .itemMember
    case .proposal: .proposalCard
    }
  }
}
