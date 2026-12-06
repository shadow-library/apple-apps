import Foundation
import ShadowCore
import ShadowStore

/// The hashed components and their order are frozen.
public enum ReaderKey: Hashable, Sendable {
  case work(NovelID)
  case progress(NovelID, device: UUID)
  case status(NovelID)
  case settings
  case book(NovelID)
  case chapter(NovelID, ChapterID)
  case image(NovelID, role: ReaderChoice<BookImageRole>, sha256: ContentDigest)

  public static let scope = ReaderCore.identifier

  public var kind: ReaderKind {
    switch self {
    case .work: .work
    case .progress: .progress
    case .status: .status
    case .settings: .settings
    case .book: .book
    case .chapter: .chapter
    case .image: .image
    }
  }

  public var novel: NovelID? {
    switch self {
    case .work(let novel), .progress(let novel, _), .status(let novel), .book(let novel), .chapter(let novel, _), .image(let novel, _, _): novel
    case .settings: nil
    }
  }

  public var ref: EntityRef {
    EntityRef(kind: kind.entityKind, key: EntityKey.natural(scope: Self.scope, kind: kind.entityKind, components: members.map(\.text)))
  }

  public var stored: JSONValue {
    .object(Dictionary(uniqueKeysWithValues: members.map { ($0.name, JSONValue.string($0.text)) }))
  }

  public init(stored: JSONValue, of ref: EntityRef) throws(ReaderUnreadable) {
    guard let kind = ReaderKind(ref.kind), let members = stored.objectValue else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    let reader = KeyReader(members: members)
    switch kind {
    case .work:
      self = .work(try reader.value("novel", ["novel"]))
    case .progress:
      let names = ["novel", "device"]
      self = .progress(try reader.value("novel", names), device: try reader.value("device", names))
    case .status:
      self = .status(try reader.value("novel", ["novel"]))
    case .settings:
      guard members.isEmpty else { throw .invalid(field: CommonField.naturalKey.rawValue) }
      self = .settings
    case .book:
      self = .book(try reader.value("novel", ["novel"]))
    case .chapter:
      let names = ["novel", "chapter"]
      self = .chapter(try reader.value("novel", names), try reader.value("chapter", names))
    case .image:
      let names = ["novel", "role", "sha256"]
      self = .image(try reader.value("novel", names), role: try reader.value("role", names), sha256: try reader.value("sha256", names))
    case .shelf, .bookmark, .source:
      throw .identity(ref)
    }
    guard self.ref == ref else { throw .keyMismatch(ref) }
  }

  private var members: [(name: String, text: String)] {
    switch self {
    case .work(let novel), .status(let novel), .book(let novel): [("novel", novel.text)]
    case .progress(let novel, let device): [("novel", novel.text), ("device", device.lowercasedString)]
    case .settings: []
    case .chapter(let novel, let chapter): [("novel", novel.text), ("chapter", chapter.text)]
    case .image(let novel, let role, let sha256): [("novel", novel.text), ("role", role.rawValue), ("sha256", sha256.hex)]
    }
  }
}

private struct KeyReader {
  let members: [String: JSONValue]

  func value<Value: ReaderValue>(_ name: String, _ expected: [String]) throws(ReaderUnreadable) -> Value {
    guard members.count == expected.count, members.keys.allSatisfy({ key in expected.contains { $0.utf8.elementsEqual(key.utf8) } }) else {
      throw .invalid(field: CommonField.naturalKey.rawValue)
    }
    guard let json = members[name], let value = Value(stored: json) else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    return value
  }
}
