import Foundation
import ShadowCore
import ShadowText

public struct PlanKnowledge: Sendable, Equatable, JSONWritable {
  public var pov: [String]
  public var learns: [KnowledgeReveal]

  public init(pov: [String], learns: [KnowledgeReveal] = []) {
    self.pov = pov
    self.learns = learns
  }

  public var json: JSONValue {
    let learned = learns.map { JSONValue.object(["entityKey": .string($0.entityKey), "factKey": .string($0.factKey)]) }
    return .object(["pov": pov.json, "learns": .array(learned)])
  }
}

public struct PlanEdit: Sendable, Equatable {
  public var body: String
  public var title: String?
  public var chapterPurpose: FieldChange<String> = .keep
  public var pov: FieldChange<String> = .keep
  public var guidance: FieldChange<String> = .keep
  public var endingContract: FieldChange<ChapterEndingContract?> = .keep
  public var knowledge: FieldChange<PlanKnowledge> = .keep
  public var direction: FieldChange<String?> = .keep
  public var contentMode: FieldChange<StoredEnum<ContentMode>?> = .keep
  public var scenes: FieldChange<[PlanScene]?> = .keep
  public var claimedMilestones: FieldChange<[String]?> = .keep
  public var isEnding: FieldChange<Bool> = .keep

  public init(body: String, title: String? = nil) {
    self.body = body
    self.title = title
  }
}

public struct DraftEdit: Sendable, Equatable {
  public var title: String?
  public var body: String
  public var summary: String?

  public init(title: String? = nil, body: String, summary: String? = nil) {
    self.title = title
    self.body = body
    self.summary = summary
  }
}

public struct DraftImport: Sendable, Equatable {
  public var prose: String
  public var title: String?
  public var summary: String?
  public var isolated: Bool?

  public init(prose: String, title: String? = nil, summary: String? = nil, isolated: Bool? = nil) {
    self.prose = prose
    self.title = title
    self.summary = summary
    self.isolated = isolated
  }
}

extension DraftImport {
  /// A file whose only level-one heading opens it names the chapter, as the exported manuscript does; "Chapter N" is only how it writes an untitled one.
  public init(markdown: String, chapter: Int) {
    self.init(prose: markdown)
    let lines = normalizeLineEndings(markdown).split(separator: "\n", omittingEmptySubsequences: false)
    guard let first = lines.firstIndex(where: { !$0.allSatisfy(\.isWhitespace) }), let heading = Self.heading(lines[first]) else { return }
    let rest = lines[(first + 1)...].drop { $0.allSatisfy(\.isWhitespace) }
    guard !rest.isEmpty, !rest.contains(where: { Self.heading($0) != nil }) else { return }
    prose = rest.joined(separator: "\n")
    if heading != "Chapter \(chapter)" { title = heading }
  }

  private static func heading(_ line: Substring) -> String? {
    guard line.hasPrefix("# ") else { return nil }
    let text = String(line.dropFirst(2)).jsTrim()
    return text.isEmpty ? nil : text
  }
}

public struct ChapterAmendment: Sendable, Equatable {
  public var content: String
  public var title: String?
  public var note: String?

  public init(content: String, title: String? = nil, note: String? = nil) {
    self.content = content
    self.title = title
    self.note = note
  }
}

public enum ApprovalIntent: Sendable, Equatable {
  case standard
  case asWritten(seen: StaleCause)
}

public enum DraftSaveOutcome: Sendable, Equatable {
  /// A revision was written; the editor rests on it from now on.
  case committed(revision: String)
  /// The text is kept in this device's working copy over the revision named, to be committed later.
  case held(base: String)
  case unchanged(revision: String)

  public var base: String {
    switch self {
    case .committed(let revision), .held(let revision), .unchanged(let revision): revision
    }
  }
}

public struct DraftVersion: Sendable, Equatable {
  public let revision: String
  /// Nil when this version cannot read the revision.
  public let source: StoredEnum<DraftSource>?
  public let restoredFrom: String?
  public let isCurrent: Bool
  public let isApproved: Bool
  public let isolated: Bool
  public let created: HLCTimestamp
}
