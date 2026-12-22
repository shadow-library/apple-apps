import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowText

public enum NovelExport {
  private static let chapterIDDomain = "com.shadow.library.novelforgecore.reading-chapter"

  public static func manuscript(novel: UUID, in transaction: ReadTransaction) throws(ExportError) -> String {
    try Manuscript.markdown(of: finalChapters(of: novel, in: transaction))
  }

  public static func package(novel: UUID, in transaction: ReadTransaction) throws(ExportError) -> PackageSource {
    let info = try exportNovel(novel, in: transaction)
    var chapters = try finalChapters(of: novel, in: transaction)
    if !chapters.contains(where: { !$0.content.jsTrim().isEmpty }) { chapters = try draftChapters(of: novel, in: transaction) }
    let entities = try storeCall { () throws(StoreError) in try EntityRecord.listing(novel: novel, in: transaction) }
    let images = try storeCall { () throws(StoreError) in try ImageRecord.listing(novel: novel, in: transaction) }
    return PackageSource(
      novel: info, chapters: chapters,
      entities: entities.entries.filter { !$0.isRemoved }.map(\.record).filter { $0.wikiVisibility != .known(.hidden) },
      images: images.entries.filter { !$0.isRemoved }.map(\.record))
  }

  private static func exportNovel(_ novel: UUID, in transaction: ReadTransaction) throws(ExportError) -> ExportNovel {
    guard case .readable(let entry) = try storeCall({ () throws(StoreError) in try NovelRecord.read(id: novel, in: transaction) }), !entry.isRemoved else {
      throw .novelNotFound(novel)
    }
    let record = entry.record
    return ExportNovel(id: record.id, name: record.name, title: record.title, brief: record.brief, premise: record.premise, themes: record.themes)
  }

  private static func finalChapters(of novel: UUID, in transaction: ReadTransaction) throws(ExportError) -> [ExportChapter] {
    let listing = try storeCall { () throws(StoreError) in try FinalChapterRecord.listing(novel: novel, in: transaction) }
    guard listing.unreadable == 0 else { throw .unreadableChapters(count: listing.unreadable) }
    return try listing.entries.map { entry throws(ExportError) in
      let text = entry.record.text
      let id = try chapterID(novel: novel, chapter: entry.record.chapter)
      return ExportChapter(number: entry.record.chapter, title: text.title, content: text.body, summary: text.summary, id: id)
    }
  }

  private static func draftChapters(of novel: UUID, in transaction: ReadTransaction) throws(ExportError) -> [ExportChapter] {
    let listing = try storeCall { () throws(StoreError) in try DraftRecord.indexedListing(novel: novel, in: transaction) }
    guard listing.unreadable == 0 else { throw .unreadableChapters(count: listing.unreadable) }
    return try listing.live.map { record throws(ExportError) in
      let content = try storeCall { () throws(StoreError) in try ChatTurnDrafts.readThrough(record.content, novel: novel, chapter: record.chapter, in: transaction) }
      return ExportChapter(number: record.chapter, title: content.title, content: content.body, id: try chapterID(novel: novel, chapter: record.chapter))
    }
  }

  private static func chapterID(novel: UUID, chapter: Int) throws(ExportError) -> String {
    do throws(NovelForgeKeyError) {
      return derivedID(chapterIDDomain, try FinalChapterRecord.ref(novel: novel, chapter: chapter).key.rawValue).uuidString.lowercased()
    } catch {
      throw .chapterKeyInvalid(chapter: chapter)
    }
  }

  private static func storeCall<Value>(_ body: () throws(StoreError) -> Value) throws(ExportError) -> Value {
    do throws(StoreError) {
      return try body()
    } catch {
      throw .store(error)
    }
  }
}

public struct PackageSource: Sendable {
  public let novel: ExportNovel
  public let chapters: [ExportChapter]
  /// The story bible entries a reader may see; hidden ones stay out with their pictures.
  public let entities: [EntityRecord]
  public let images: [ImageRecord]
}

extension VaultStore {
  public func exportManuscript(novel: UUID) async throws(ExportError) -> String {
    try await readExport { transaction throws(ExportError) in try NovelExport.manuscript(novel: novel, in: transaction) }
  }

  public func exportPackage(novel: UUID, at date: Date = Date()) async throws(ExportError) -> NovelPackage {
    let source = try await readExport { transaction throws(ExportError) in try NovelExport.package(novel: novel, in: transaction) }
    return try NovelPackage.build(novel: source.novel, chapters: source.chapters, art: await ExportArtLoader.load(source, from: self), at: date)
  }

  private func readExport<Value: Sendable>(_ body: @Sendable (ReadTransaction) throws(ExportError) -> Value) async throws(ExportError) -> Value {
    do {
      return try await read { transaction in try body(transaction) }
    } catch {
      if case .aborted(let cause) = error, let export = cause as? ExportError { throw export }
      throw .store(error)
    }
  }
}
