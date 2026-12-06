import Foundation

public enum LibraryStatus: String, CaseIterable, Sendable {
  case reading
  case planned
  case finished
  case onHold = "on_hold"
  case dropped
}

/// Two shelf changes made at once on two devices keep the later list.
public struct ReadingStatusRecord: KeyedReaderRecord {
  public static let kind = ReaderKind.status
  public static let ratings = 1...5

  public let novel: NovelID
  public var status: ReaderChoice<LibraryStatus>
  public var rating: Int?
  public var shelves: [UUID]
  public var addedAtMillis: Int64
  public var finishedAtMillis: Int64?

  public init(
    novel: NovelID, status: ReaderChoice<LibraryStatus> = .known(.planned), rating: Int? = nil, shelves: [UUID] = [], addedAtMillis: Int64,
    finishedAtMillis: Int64? = nil
  ) {
    self.novel = novel
    self.status = status
    self.rating = rating
    self.shelves = shelves
    self.addedAtMillis = addedAtMillis
    self.finishedAtMillis = finishedAtMillis
  }

  public init(key: ReaderKey, reading reader: ReaderMemberReader<StatusField>) throws(ReaderUnreadable) {
    guard case .status(let novel) = key else { throw .identity(key.ref) }
    let shelves: [UUID] = try reader.required(.shelves)
    guard Set(shelves).count == shelves.count else { throw .invalid(field: StatusField.shelves.rawValue) }
    self.init(
      novel: novel, status: try reader.required(.status), rating: try reader.optional(.rating, within: Self.ratings), shelves: shelves,
      addedAtMillis: try reader.required(.addedAtMillis), finishedAtMillis: try reader.optional(.finishedAtMillis))
  }

  public var key: ReaderKey { .status(novel) }

  public var members: ReaderMembers<StatusField> {
    var members = ReaderMembers<StatusField>()
    members.put(.status, status)
    members.put(.rating, rating)
    members.put(.shelves, shelves)
    members.put(.addedAtMillis, addedAtMillis)
    members.put(.finishedAtMillis, finishedAtMillis)
    return members
  }
}
