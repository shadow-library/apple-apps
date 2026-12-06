import Foundation

public struct ShelfRecord: IdentifiedReaderRecord, RemovableReaderRecord {
  public static let kind = ReaderKind.shelf

  public let id: UUID
  public var name: String
  public var order: Int

  public init(id: UUID, name: String, order: Int) {
    self.id = id
    self.name = name
    self.order = order
  }

  public init(id: UUID, reading reader: ReaderMemberReader<ShelfField>) throws(ReaderUnreadable) {
    self.init(id: id, name: try reader.required(.name), order: try reader.required(.order))
  }

  public var members: ReaderMembers<ShelfField> {
    var members = ReaderMembers<ShelfField>()
    members.put(.name, name)
    members.put(.order, order)
    return members
  }
}
