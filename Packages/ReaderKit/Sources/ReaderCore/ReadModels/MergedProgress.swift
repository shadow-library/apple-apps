import Foundation

public struct DeviceProgress: Hashable, Sendable {
  public let device: UUID
  public let deviceName: String
  public let position: ReadingPosition
  public let furthest: FurthestPosition
  public let updatedAtMillis: Int64

  init(_ record: ReadingProgressRecord) {
    device = record.device
    deviceName = record.deviceName
    position = record.position
    furthest = record.furthest
    updatedAtMillis = record.updatedAtMillis
  }
}

public struct MergedProgress: Hashable, Sendable {
  public let current: DeviceProgress
  public let furthest: FurthestPosition
  public let deviceRows: [DeviceProgress]
  public let furthestChapterIndex: Int?
  public let isApproximate: Bool

  public var currentAnchor: ReadingAnchor { ReadingAnchor(position: current.position) }

  public static func merge(rows: [ReadingProgressRecord], chapterOrder: [ChapterID]?, policy: ProgressPolicy = .standard) -> MergedProgress? {
    let ordered = rows.map(DeviceProgress.init).sorted { ($0.updatedAtMillis, $0.device.uuidString) > ($1.updatedAtMillis, $1.device.uuidString) }
    guard let newest = ordered.first else { return nil }
    guard let chapterOrder else {
      return MergedProgress(
        current: newest, furthest: newest.furthest, deviceRows: ordered, furthestChapterIndex: nil, isApproximate: Set(ordered.map(\.furthest)).count > 1)
    }
    let furthest = ordered.dropFirst().reduce(newest.furthest) { policy.furthest(current: $0, candidate: $1.furthest, chapterOrder: chapterOrder) }
    let known = Set(chapterOrder)
    let unresolved = ordered.contains { !known.contains($0.furthest.chapter) }
    return MergedProgress(
      current: newest, furthest: furthest, deviceRows: ordered, furthestChapterIndex: chapterOrder.firstIndex(of: furthest.chapter),
      isApproximate: unresolved && Set(ordered.map(\.furthest)).count > 1)
  }
}
