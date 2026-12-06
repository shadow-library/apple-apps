import Foundation
import GRDB
import ShadowStore

public struct LibrarySearch: Sendable {
  public static let defaultLimit = 50
  public static let maximumLimit = 200
  public static let defaultScanLimit = 60_000

  public let stores: ReaderStores
  let scanLimit: Int

  public init(stores: ReaderStores) {
    self.init(stores: stores, scanLimit: Self.defaultScanLimit)
  }

  init(stores: ReaderStores, scanLimit: Int) {
    self.stores = stores
    self.scanLimit = scanLimit
  }

  public func search(_ text: String, scope: SearchScope = .all, limit: Int = LibrarySearch.defaultLimit) async throws(SearchIndexError) -> SearchResults {
    let query = try SearchQuery(text)
    let limit = min(max(limit, 1), Self.maximumLimit)
    let works = try await liveWorks(in: scope)
    let found = try await passages(for: query, scope: scope, limit: limit, works: works)
    if Task.isCancelled { throw .cancelled }
    var byNovel = [NovelID: [PassageHit]]()
    for hit in found.hits.prefix(limit) { byNovel[hit.novel, default: []].append(hit.passage) }
    var groups = [SearchGroup]()
    var matched = Set<NovelID>()
    if case .all = scope {
      for work in works.values {
        guard let match = Self.workMatch(of: work, terms: query.terms) else { continue }
        matched.insert(work.novel)
        groups.append(SearchGroup(novel: work.novel, title: work.title, author: work.author, workMatch: match, passages: Self.ordered(byNovel[work.novel] ?? [])))
      }
    }
    for (novel, hits) in byNovel where !matched.contains(novel) {
      guard let work = works[novel] else { continue }
      groups.append(SearchGroup(novel: novel, title: work.title, author: work.author, workMatch: nil, passages: Self.ordered(hits)))
    }
    groups.sort { first, second in
      if (first.workMatch != nil) != (second.workMatch != nil) { return first.workMatch != nil }
      if first.passages.isEmpty != second.passages.isEmpty { return !first.passages.isEmpty }
      let firstBest = Self.best(first.passages)
      let secondBest = Self.best(second.passages)
      if firstBest != secondBest { return firstBest > secondBest }
      let titles = first.title.localizedStandardCompare(second.title)
      if titles != .orderedSame { return titles == .orderedAscending }
      return first.novel < second.novel
    }
    return SearchResults(query: query.text, groups: groups, isTruncated: found.isTruncated || found.hits.count > limit)
  }

  private struct Resolved: Sendable {
    let novel: NovelID
    let passage: PassageHit
  }

  private static func best(_ passages: [PassageHit]) -> Double { passages.map(\.rank).max() ?? -.infinity }

  private static func ordered(_ passages: [PassageHit]) -> [PassageHit] {
    passages.sorted { first, second in
      if first.rank != second.rank { return first.rank > second.rank }
      if first.chapterNumber != second.chapterNumber { return first.chapterNumber < second.chapterNumber }
      return first.paragraphIndex < second.paragraphIndex
    }
  }

  private static func workMatch(of work: WorkRecord, terms: [String]) -> WorkMatch? {
    let fields = [work.title, work.author].compactMap { $0 }
    guard terms.allSatisfy({ term in fields.contains { SearchFolding.contains($0, term) } }) else { return nil }
    if terms.contains(where: { SearchFolding.contains(work.title, $0) }) {
      return WorkMatch(kind: .title, snippet: SnippetBuilder.make(work.title, terms: terms))
    }
    guard let author = work.author else { return nil }
    return WorkMatch(kind: .author, snippet: SnippetBuilder.make(author, terms: terms))
  }

  private func liveWorks(in scope: SearchScope) async throws(SearchIndexError) -> [NovelID: WorkRecord] {
    do {
      return try await stores.main.read { transaction in
        var works = [NovelID: WorkRecord]()
        for entry in try WorkRecord.listing(in: transaction).entries where !entry.isRemoved {
          if case .novel(let novel) = scope, novel != entry.record.novel { continue }
          works[entry.record.novel] = entry.record
        }
        return works
      }
    } catch {
      if Task.isCancelled { throw .cancelled }
      throw .store(error)
    }
  }

  private func passages(
    for query: SearchQuery, scope: SearchScope, limit: Int, works: [NovelID: WorkRecord]
  ) async throws(SearchIndexError) -> (hits: [Resolved], isTruncated: Bool) {
    let scanned = query.scannedTerms
    let expression = query.matchExpression
    let fetch = scanLimit
    do {
      return try await stores.content.read { transaction in
        let database = transaction.database
        guard try SearchTables.exist(in: database) else { return ([], false) }
        let novel: String? = if case .novel(let id) = scope { id.text } else { nil }
        var arguments = StatementArguments()
        var sql: String
        if let expression {
          sql = """
            SELECT p.novel, p.chapter, p.position, p.hash, p.text, c.paragraphs, bm25(\(SearchTables.text)) AS score
            FROM \(SearchTables.text) JOIN \(SearchTables.paragraph) p ON p.id = \(SearchTables.text).rowid
            JOIN \(SearchTables.chapter) c ON c.novel = p.novel AND c.chapter = p.chapter
            WHERE \(SearchTables.text) MATCH ?
            """
          arguments += [expression]
          if let novel {
            sql += " AND p.novel = ?"
            arguments += [novel]
          }
          sql += " ORDER BY score, p.id LIMIT ?"
        } else {
          sql = """
            SELECT p.novel, p.chapter, p.position, p.hash, p.text, c.paragraphs, 0.0 AS score
            FROM \(SearchTables.paragraph) p JOIN \(SearchTables.chapter) c ON c.novel = p.novel AND c.chapter = p.chapter
            WHERE 1 = 1
            """
          if let novel {
            sql += " AND p.novel = ?"
            arguments += [novel]
          }
          if let first = scanned.first, SearchFolding.isFoldingStable(first) {
            sql += " AND instr(p.text, ?) > 0"
            arguments += [first]
          }
          sql += " ORDER BY p.id LIMIT ?"
        }
        arguments += [fetch]
        var hits = [Resolved]()
        var read = 0
        var chapters = [ReaderKey: ChapterRecord?]()
        let cursor = try GRDB.Row.fetchCursor(database, sql: sql, arguments: arguments)
        while let row = try cursor.next() {
          if Task.isCancelled { return (hits, false) }
          read += 1
          let text: String = row["text"]
          guard scanned.allSatisfy({ SearchFolding.contains(text, $0) }) else { continue }
          guard let novel = NovelID(row["novel"]), let chapter = ChapterID(row["chapter"]), let hash = ParagraphHash(row["hash"]), works[novel] != nil else { continue }
          let key = ReaderKey.chapter(novel, chapter)
          if chapters[key] == nil {
            let entry = try ChapterRecord.read(key: key, in: transaction).entry
            chapters[key] = .some(entry.flatMap { $0.isRemoved ? nil : $0.record })
          }
          guard let record = chapters[key] ?? nil else { continue }
          let position: Int = row["position"]
          let count: Int = row["paragraphs"]
          let score: Double = row["score"]
          let passage = PassageHit(
            chapter: chapter, chapterNumber: record.number, chapterTitle: record.title, paragraphIndex: position, paragraphHash: hash,
            snippet: SnippetBuilder.make(text, terms: query.terms), rank: -score,
            target: ReadingAnchor(chapter: chapter, fraction: Self.fraction(ofParagraph: position, of: count), paragraphIndex: position, paragraphHash: hash))
          hits.append(Resolved(novel: novel, passage: passage))
          if hits.count > limit { return (hits, true) }
        }
        return (hits, read >= fetch)
      }
    } catch {
      if Task.isCancelled { throw .cancelled }
      throw .store(error)
    }
  }

  private static func fraction(ofParagraph index: Int, of count: Int) -> ReadingFraction {
    guard count > 0 else { return .start }
    guard index < count - 1 else { return .end }
    return ReadingFraction(clamping: Double(max(0, index)) / Double(count))
  }
}
