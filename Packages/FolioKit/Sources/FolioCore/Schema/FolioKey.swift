import Foundation
import ShadowCore
import ShadowStore

/// Records there is at most one of on every device. The hashed components and their order are frozen.
public enum FolioKey: Hashable, Sendable {
  case pageTag(PageID, TagID)
  case cell(row: PageID, PropertyID)
  case settings

  public static let scope = FolioCore.identifier

  public var kind: FolioKind {
    switch self {
    case .pageTag: .pageTag
    case .cell: .cell
    case .settings: .settings
    }
  }

  public var ref: EntityRef {
    EntityRef(kind: kind.entityKind, key: EntityKey.natural(scope: Self.scope, kind: kind.entityKind, components: members.map(\.text)))
  }

  public var stored: JSONValue { .object(Dictionary(uniqueKeysWithValues: members.map { ($0.name, JSONValue.string($0.text)) })) }

  public init(stored: JSONValue, of ref: EntityRef) throws(FolioUnreadable) {
    guard let kind = FolioKind(ref.kind), let members = stored.objectValue else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    switch kind {
    case .pageTag: self = .pageTag(try Self.id("page", in: members, of: 2), try Self.id("tag", in: members, of: 2))
    case .cell: self = .cell(row: try Self.id("row", in: members, of: 2), try Self.id("property", in: members, of: 2))
    case .settings:
      guard members.isEmpty else { throw .invalid(field: CommonField.naturalKey.rawValue) }
      self = .settings
    case .page, .block, .tag, .property, .option, .view, .template, .version, .conflict: throw .identity(ref)
    }
    guard self.ref == ref else { throw .keyMismatch(ref) }
  }

  private var members: [(name: String, text: String)] {
    switch self {
    case .pageTag(let page, let tag): [("page", page.text), ("tag", tag.text)]
    case .cell(let row, let property): [("row", row.text), ("property", property.text)]
    case .settings: []
    }
  }

  private static func id<Scope>(_ name: String, in members: [String: JSONValue], of count: Int) throws(FolioUnreadable) -> FolioID<Scope> {
    guard members.count == count, let json = members[name], let id = FolioID<Scope>(stored: json) else { throw .invalid(field: CommonField.naturalKey.rawValue) }
    return id
  }
}
