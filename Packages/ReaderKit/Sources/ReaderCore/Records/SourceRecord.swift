import Foundation

public enum SourceKind: String, CaseIterable, Sendable {
  case catalog
}

public struct SourceRecord: IdentifiedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.source

  public let id: UUID
  public var name: String
  public var url: SourceURL
  public var sourceKind: ReaderChoice<SourceKind>
  public var indexedAtMillis: Int64?

  public init(id: UUID, name: String, url: SourceURL, sourceKind: ReaderChoice<SourceKind> = .known(.catalog), indexedAtMillis: Int64? = nil) {
    self.id = id
    self.name = name
    self.url = url
    self.sourceKind = sourceKind
    self.indexedAtMillis = indexedAtMillis
  }

  public init(id: UUID, reading reader: ReaderMemberReader<SourceField>) throws(ReaderUnreadable) {
    self.init(
      id: id, name: try reader.required(.name), url: try reader.required(.url), sourceKind: try reader.required(.kind), indexedAtMillis: try reader.optional(.indexedAtMillis))
  }

  public var members: ReaderMembers<SourceField> {
    var members = ReaderMembers<SourceField>()
    members.put(.name, name)
    members.put(.url, url)
    members.put(.kind, sourceKind)
    members.put(.indexedAtMillis, indexedAtMillis)
    return members
  }
}
