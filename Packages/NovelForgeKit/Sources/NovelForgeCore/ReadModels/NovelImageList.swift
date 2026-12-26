import Foundation
import ShadowStore

public struct NovelImageList: ReadModel {
  public let images: [ImageRecord]
  /// The keys of images the author removed, which a chapter's text may still name.
  public let removed: Set<String>
  public let unreadable: Int

  public static let empty = NovelImageList(images: [], unreadable: 0)

  public init(images: [ImageRecord], removed: Set<String> = [], unreadable: Int) {
    self.images = images
    self.removed = removed
    self.unreadable = unreadable
  }

  public var cover: ImageRecord? { images.first { $0.role == .known(.cover) } }

  public func pictures(of entity: String) -> [ImageRecord] {
    images.filter { $0.isPicture(of: entity) }
  }

  public func scenes(of chapter: Int) -> [ImageRecord] {
    images.filter { $0.role == .known(.scene) && $0.chapter == chapter }
  }

  public static func load(_ novel: UUID, in transaction: ReadTransaction) throws(StoreError) -> NovelImageList {
    let listing = try ImageRecord.listing(novel: novel, in: transaction)
    let live = listing.entries.filter { !$0.isRemoved }.map(\.record).sorted { ($0.position, $0.image) < ($1.position, $1.image) }
    let removed = Set(listing.entries.filter(\.isRemoved).map(\.record.image))
    return NovelImageList(images: live, removed: removed, unreadable: listing.unreadable)
  }
}
