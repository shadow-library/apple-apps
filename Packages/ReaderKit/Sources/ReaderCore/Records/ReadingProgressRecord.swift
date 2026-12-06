import Foundation

public struct ReadingPosition: Hashable, Sendable {
  public let chapter: ChapterID
  public let fraction: ReadingFraction
  public let paragraphIndex: Int
  public let paragraphHash: ParagraphHash?

  public init(chapter: ChapterID, fraction: ReadingFraction, paragraphIndex: Int, paragraphHash: ParagraphHash? = nil) {
    self.chapter = chapter
    self.fraction = fraction
    self.paragraphIndex = paragraphIndex
    self.paragraphHash = paragraphHash
  }
}

public struct FurthestPosition: Hashable, Sendable {
  public let chapter: ChapterID
  public let fraction: ReadingFraction

  public init(chapter: ChapterID, fraction: ReadingFraction) {
    self.chapter = chapter
    self.fraction = fraction
  }
}

/// One row per device, so no device overwrites another's place; readers take the newest place and the furthest of all rows.
public struct ReadingProgressRecord: KeyedReaderRecord {
  public static let kind = ReaderKind.progress

  public let novel: NovelID
  public let device: UUID
  public var position: ReadingPosition
  public var furthest: FurthestPosition
  public var updatedAtMillis: Int64
  public var deviceName: String

  public init(novel: NovelID, device: UUID, position: ReadingPosition, furthest: FurthestPosition, updatedAtMillis: Int64, deviceName: String) {
    self.novel = novel
    self.device = device
    self.position = position
    self.furthest = furthest
    self.updatedAtMillis = updatedAtMillis
    self.deviceName = deviceName
  }

  public init(key: ReaderKey, reading reader: ReaderMemberReader<ProgressField>) throws(ReaderUnreadable) {
    guard case .progress(let novel, let device) = key else { throw .identity(key.ref) }
    let position = ReadingPosition(
      chapter: try reader.required(.chapterID), fraction: try reader.required(.fraction), paragraphIndex: try reader.required(.paragraphIndex, within: Counts.natural),
      paragraphHash: try reader.optional(.paragraphHash))
    let furthest = FurthestPosition(chapter: try reader.required(.furthestChapterID), fraction: try reader.required(.furthestFraction))
    self.init(
      novel: novel, device: device, position: position, furthest: furthest, updatedAtMillis: try reader.required(.updatedAtMillis),
      deviceName: try reader.required(.deviceName))
  }

  public var key: ReaderKey { .progress(novel, device: device) }

  public var members: ReaderMembers<ProgressField> {
    var members = ReaderMembers<ProgressField>()
    members.put(.chapterID, position.chapter)
    members.put(.fraction, position.fraction)
    members.put(.paragraphIndex, position.paragraphIndex)
    members.put(.paragraphHash, position.paragraphHash)
    members.put(.furthestChapterID, furthest.chapter)
    members.put(.furthestFraction, furthest.fraction)
    members.put(.updatedAtMillis, updatedAtMillis)
    members.put(.deviceName, deviceName)
    return members
  }
}
