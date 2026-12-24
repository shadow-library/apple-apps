import Foundation
import ShadowCore
import ShadowStore

public protocol FolioScope: Sendable {
  static var kind: FolioKind { get }
}

/// The id of one kind of record, so that a page's id is never passed where a block's is asked for.
public struct FolioID<Scope: FolioScope>: Hashable, Comparable, Sendable, CustomStringConvertible {
  public let uuid: UUID

  public init(_ uuid: UUID) {
    self.uuid = uuid
  }

  public init?(_ text: String) {
    guard let uuid = UUID(uuidString: text) else { return nil }
    self.uuid = uuid
  }

  public init?(_ ref: EntityRef) {
    guard ref.kind == Scope.kind.entityKind, let uuid = UUID(uuidString: ref.key.rawValue), EntityKey(uuid: uuid) == ref.key else { return nil }
    self.uuid = uuid
  }

  public static func new() -> FolioID { FolioID(UUID.v7()) }

  public var ref: EntityRef { EntityRef(kind: Scope.kind.entityKind, key: EntityKey(uuid: uuid)) }
  public var text: String { uuid.lowercasedString }
  public var description: String { text }

  public static func < (lhs: FolioID, rhs: FolioID) -> Bool { lhs.uuid < rhs.uuid }
}

extension FolioID: Codable {
  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    guard let id = FolioID(try container.decode(String.self)) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid id") }
    self = id
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(text)
  }
}

extension FolioID: StoredValue {
  public init?(stored: JSONValue) {
    guard let uuid = UUID(stored: stored) else { return nil }
    self.uuid = uuid
  }

  public var stored: JSONValue { .string(text) }
}

public enum PageScope: FolioScope { public static let kind = FolioKind.page }
public enum BlockScope: FolioScope { public static let kind = FolioKind.block }
public enum TagScope: FolioScope { public static let kind = FolioKind.tag }
public enum PropertyScope: FolioScope { public static let kind = FolioKind.property }
public enum OptionScope: FolioScope { public static let kind = FolioKind.option }
public enum ViewScope: FolioScope { public static let kind = FolioKind.view }
public enum TemplateScope: FolioScope { public static let kind = FolioKind.template }
public enum VersionScope: FolioScope { public static let kind = FolioKind.version }
public enum ConflictScope: FolioScope { public static let kind = FolioKind.conflict }

public typealias PageID = FolioID<PageScope>
public typealias BlockID = FolioID<BlockScope>
public typealias TagID = FolioID<TagScope>
public typealias PropertyID = FolioID<PropertyScope>
public typealias OptionID = FolioID<OptionScope>
public typealias ViewID = FolioID<ViewScope>
public typealias TemplateID = FolioID<TemplateScope>
public typealias VersionID = FolioID<VersionScope>
public typealias ConflictID = FolioID<ConflictScope>
