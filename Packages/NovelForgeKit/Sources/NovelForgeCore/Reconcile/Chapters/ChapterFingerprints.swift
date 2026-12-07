import Foundation
import ShadowCore
import ShadowText

public enum ChapterFingerprint {
  public static let separator: Character = ":"

  /// The `plan_terms_digest` an approval of this plan head records; pass nil for no plan or a removed one.
  public static func planTerms(_ contract: ChapterContract?) -> String {
    guard let contract else { return terms(pov: [], learns: [], claims: []) }
    return terms(pov: contract.pov, learns: contract.reveals.map { ($0.entityKey, $0.factKey) }, claims: contract.claimedMilestones)
  }

  public static func learns(_ contract: ChapterContract) -> String {
    learns(pov: contract.pov, learns: contract.reveals.map { ($0.entityKey, $0.factKey) })
  }

  static func terms(pov: [String], learns pairs: [(String, String)], claims: [String]) -> String {
    "\(learns(pov: pov, learns: pairs))\(separator)\(digest(.array(sortedSet(claims.map(nfc)).map(JSONValue.string))))"
  }

  static func learns(pov: [String], learns pairs: [(String, String)]) -> String {
    let counted = pov.contains { !$0.isEmpty } ? pairs : []
    var seen = Set<[UInt16]>()
    let unique = counted.map { (nfc($0.0), nfc($0.1)) }.filter { seen.insert(Array("\($0.0)\u{0}\($0.1)".utf16)).inserted }
    let sorted = unique.sorted { left, right in
      left.0 == right.0 ? JSText.codeUnitPrecedes(left.1, right.1) : JSText.codeUnitPrecedes(left.0, right.0)
    }
    return digest(.array(sorted.map { .array([.string($0.0), .string($0.1)]) }))
  }

  /// The learns half of a recorded terms digest.
  static func learnsPart(of terms: String) -> Substring? {
    let parts = terms.split(separator: separator, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }
    return parts[0]
  }

  static func digest(_ value: JSONValue) -> String {
    sha256Hex(String(decoding: CanonicalJSON.encode(value), as: UTF8.self))
  }

  private static func nfc(_ text: String) -> String { text.jsNormalize(.nfc) }

  private static func sortedSet(_ keys: [String]) -> [String] {
    keys.jsUnique().jsSorted()
  }
}

/// What a draft revision was written against (rule 2 of `ChapterFingerprint`).
public struct DraftUpstream: Sendable, Equatable {
  public enum Entry: Sendable, Equatable {
    case canon(chapter: Int, digest: String?)
    case draft(chapter: Int, revision: String?, taught: String?)

    public var chapter: Int {
      switch self {
      case .canon(let chapter, _), .draft(let chapter, _, _): chapter
      }
    }
  }

  public let entries: [Entry]

  public init(entries: [Entry]) {
    self.entries = entries
  }

  /// Whether the entries have rule 2's shape for a draft of `chapter`: none for chapter 1; otherwise every chapter up to `chapter - 1` once, ascending, from chapter
  /// 1 or from a canon entry, the rest draft entries.
  func fits(chapter: Int) -> Bool {
    guard chapter > 1 else { return entries.isEmpty }
    guard let first = entries.first, first.chapter >= 1, entries.last?.chapter == chapter - 1 else { return false }
    guard zip(entries, entries.dropFirst()).allSatisfy({ $1.chapter == $0.chapter + 1 }) else { return false }
    guard entries.dropFirst().allSatisfy({ if case .draft = $0 { true } else { false } }) else { return false }
    if case .canon = first { return true }
    return first.chapter == 1
  }
}

private enum UpstreamMember: String, CaseIterable, FieldName {
  case chapters
}

private enum UpstreamEntryMember: String, CaseIterable, FieldName {
  case chapter
  case canon
  case draft
  case taught
}

extension DraftUpstream: JSONRepresentable {
  public init?(json: JSONValue) {
    guard let items = json.objectValue?[UpstreamMember.chapters.rawValue]?.arrayValue else { return nil }
    var entries = [Entry]()
    for item in items {
      guard let members = item.objectValue, let chapter = members[UpstreamEntryMember.chapter.rawValue].flatMap(Int.init(json:)) else { return nil }
      let text = { (member: UpstreamEntryMember) -> String?? in
        guard let value = members[member.rawValue] else { return .none }
        if value.isNull { return .some(nil) }
        return value.stringValue.map { .some($0) }
      }
      switch (text(.canon), text(.draft)) {
      case (.some(let digest), .none) where members[UpstreamEntryMember.taught.rawValue] == nil:
        entries.append(.canon(chapter: chapter, digest: digest))
      case (.none, .some(let revision)):
        guard let taught = members[UpstreamEntryMember.taught.rawValue] == nil ? .some(nil) : text(.taught) else { return nil }
        entries.append(.draft(chapter: chapter, revision: revision, taught: taught))
      default:
        return nil
      }
    }
    self.init(entries: entries)
  }

  public var json: JSONValue {
    let items = entries.map { entry -> JSONValue in
      switch entry {
      case .canon(let chapter, let digest):
        [UpstreamEntryMember.chapter.rawValue: chapter.json, UpstreamEntryMember.canon.rawValue: digest.json]
      case .draft(let chapter, let revision, let taught):
        [UpstreamEntryMember.chapter.rawValue: chapter.json, UpstreamEntryMember.draft.rawValue: revision.json, UpstreamEntryMember.taught.rawValue: taught.json]
      }
    }
    return [UpstreamMember.chapters.rawValue: .array(items)]
  }
}
