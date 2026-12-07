import Foundation
import ShadowStore
import ShadowSync

/// A downloaded novel's cover is its live book's cover image, found among the store's images without listing chapters; a novel this device has not
/// downloaded, or one it removed, may still show the work's thumbnail, which travels with the library.
public struct CoverReads: Sendable {
  public let stores: ReaderStores

  public init(stores: ReaderStores) {
    self.stores = stores
  }

  public func cover(of novel: NovelID) async throws(ContentReadError) -> BookImageRecord? {
    do {
      return try await stores.content.read { transaction in
        guard let book = try BookRecord.read(key: .book(novel), in: transaction).entry, !book.isRemoved else { return nil }
        return try BookImageRecord.listing(of: novel, in: transaction).entries.filter { !$0.isRemoved && $0.record.role.known == .cover && $0.record.blob != nil }
          .map(\.record).min { $0.position < $1.position }
      }
    } catch {
      throw ContentReadError(error)
    }
  }

  /// The work's thumbnail, removed works included, so a novel brought back keeps its cover.
  public func thumbnail(of novel: NovelID) async throws(ContentReadError) -> BlobID? {
    do {
      return try await stores.main.read { transaction in try WorkRecord.read(key: .work(novel), in: transaction).entry?.record.coverThumb }
    } catch {
      throw ContentReadError(error)
    }
  }

  /// Nil while this device does not hold the thumbnail's file; sync fetches it on demand.
  public func thumbnailData(_ blob: BlobID) async throws(ContentReadError) -> Data? {
    let url: URL?
    do {
      url = try await stores.blobs(.main).localURL(of: blob)
    } catch {
      throw .blob(error)
    }
    guard let url else { return nil }
    return try? Data(contentsOf: url)
  }
}
