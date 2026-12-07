import ShadowStore
import ShadowSync

public struct RemovedDownload: Sendable, Equatable {
  public let chapters: Int
  public let images: Int
  public let released: Set<BlobID>
  public let shared: Set<BlobID>
}

/// Records are marked removed, never purged, since a purged natural key can never be written again. They stop naming their blobs, but the files stay on this
/// device until the sync kernel's collector frees them, while sync is attached, or `ContentRelease` does, on a library that has never joined sync.
public enum ContentRemoval {
  public static func removeDownload(of novel: NovelID, in stores: ReaderStores) async throws(ContentWriteError) -> RemovedDownload {
    do {
      return try await stores.content.write { transaction in
        let (state, index) = try BlobIndex.read(novel, in: transaction)
        let held = state.blobs
        for chapter in state.chapters {
          if chapter.record.blob != nil { try ChapterRecord.edit(chapter.record.ref, in: &transaction) { $0.blob = nil } }
          if !chapter.isRemoved { try ChapterRecord.remove(chapter.record.ref, in: &transaction) }
        }
        for image in state.images {
          if image.record.blob != nil { try BookImageRecord.edit(image.record.ref, in: &transaction) { $0.blob = nil } }
          if !image.isRemoved { try BookImageRecord.remove(image.record.ref, in: &transaction) }
        }
        if let book = state.book, !book.isRemoved { try BookRecord.remove(book.record.ref, in: &transaction) }
        let shared = held.filter { index.named[$0, default: []].contains { $0 != novel } }
        return RemovedDownload(chapters: state.liveChapters.count, images: state.liveImages.count, released: held.subtracting(shared), shared: shared)
      }
    } catch {
      throw .failure(error)
    }
  }
}
