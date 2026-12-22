import Foundation
import ShadowReading
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("Library search", TestTimeLimit.standard)
struct LibrarySearchTests {
  private typealias Fixture = ReaderStoreFixture

  private let latin = [
    "# The Salt Road\n\nThe lamp flickered twice.\n\nCrème brûlée at the harbour café.",
    "# Static\n\nThe radio hissed at dawn.\n\nNAÏVE sailors trusted the Zebra clock.",
  ]

  private func passages(_ query: String, in searched: SearchHarness, scope: SearchScope = .all) async throws -> [PassageHit] {
    try await searched.search.search(query, scope: scope).groups.flatMap(\.passages)
  }

  @Test func shouldMatchLatinTextIgnoringCaseAndDiacritics() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(latin))
      #expect(try await passages("creme brulee", in: searched).count == 1)
      #expect(try await passages("CAFE", in: searched).count == 1)
      #expect(try await passages("naive", in: searched).count == 1)
      #expect(try await passages("Café", in: searched).first?.snippet.matches.count == 1)
      #expect(try await passages("lamp", in: searched).first?.chapterNumber == 1)
      #expect(try await passages("nothing like this", in: searched).isEmpty)
    }
  }

  @Test func shouldFindChineseQueriesOfOneTwoAndThreeOrMoreCharacters() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(["# 雪国\n\n国境の長いトンネルを抜けると雪国であった。\n\n北京と東京の夜は長い。"]))
      #expect(try await passages("雪", in: searched).count == 2)
      #expect(try await passages("北京", in: searched).count == 1)
      #expect(try await passages("長いトンネル", in: searched).count == 1)
      #expect(try await passages("京", in: searched).count == 1)
      let hit = try #require(try await passages("北京", in: searched).first)
      #expect(hit.snippet.matches.count == 1)
      #expect(
        String(
          hit.snippet.text.utf16[
            hit.snippet.text.utf16.index(
              hit.snippet.text.utf16.startIndex, offsetBy: hit.snippet.matches[0].lowerBound)..<hit.snippet.text.utf16.index(
                hit.snippet.text.utf16.startIndex, offsetBy: hit.snippet.matches[0].upperBound)]) == "北京")
    }
  }

  @Test func shouldCombineLongAndShortTermsInOneQuery() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(latin))
      #expect(try await passages("zebra cl", in: searched).count == 1)
      #expect(try await passages("zebra qq", in: searched).isEmpty)
      #expect(try await passages("lamp at", in: searched).isEmpty)
      #expect(try await passages("hissed at", in: searched).count == 1)
    }
  }

  @Test func shouldReturnTheHitsParagraphIdentityAsAReadingTarget() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(latin))
      let hit = try #require(try await passages("hissed", in: searched).first)
      let document = try MarkdownParser().chapter(latin[1])
      let identity = document.paragraphs[hit.paragraphIndex]
      #expect(hit.paragraphHash == identity.hash)
      #expect(hit.target.paragraphIndex == hit.paragraphIndex)
      #expect(hit.target.paragraphHash == identity.hash)
      #expect(hit.target.chapter == hit.chapter)
      #expect(hit.target.relocate(in: document).quality == .exact)
      #expect(hit.chapterTitle == "Chapter 2")
      #expect(hit.matchKind == .text)
    }
  }

  @Test func shouldGroupHitsByNovelAndNarrowToOneNovel() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(latin))
      try await searched.add(.searchable(id: "tide-and-tin-77aa", title: "Tide & Tin", author: nil, ["# Tin\n\nThe lamp is lit in the tower."]))
      let all = try await searched.search.search("lamp")
      #expect(Set(all.groups.map(\.title)) == ["Salt & Static", "Tide & Tin"])
      #expect(all.passageCount == 2)
      let one = try await searched.search.search("lamp", scope: .novel(try Fixture.novel("tide-and-tin-77aa")))
      #expect(one.groups.map(\.title) == ["Tide & Tin"])
    }
  }

  @Test func shouldFindANovelWithoutContentByItsTitleOrAuthor() async throws {
    try await SearchHarness.with { searched in
      let ghost = try Fixture.work()
      _ = try await searched.harness.stores.main.write { transaction in try ghost.create(in: &transaction) }
      let byTitle = try await searched.search.search("static")
      #expect(byTitle.groups.count == 1)
      #expect(byTitle.groups[0].workMatch?.kind == .title)
      #expect(byTitle.groups[0].workMatch?.snippet.matches == [7..<13])
      #expect(byTitle.groups[0].passages.isEmpty)
      let byAuthor = try await searched.search.search("okafor")
      #expect(byAuthor.groups.first?.workMatch?.kind == .author)
      #expect(try await searched.search.search("qq").groups.isEmpty)
    }
  }

  @Test func shouldListATitleMatchBeforeNovelsMatchedOnlyByTheirText() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(id: "salt-and-static-3f1c", title: "Salt & Static", ["# One\n\nA lamp."]))
      try await searched.add(.searchable(id: "tide-and-tin-77aa", title: "The Lamp Tower", author: nil, ["# Tin\n\nNothing."]))
      let groups = try await searched.search.search("lamp").groups
      #expect(groups.map(\.title) == ["The Lamp Tower", "Salt & Static"])
    }
  }

  @Test func shouldTreatSearchSyntaxAsLiteralText() async throws {
    try await SearchHarness.with { searched in
      let hostile = "He wrote \"quoted\" words, a*b, NEAR(x y), x OR y, (parens), -minus and text:column."
      try await searched.add(.searchable([hostile, "# Plain\n\nquoted words and nothing else, plain OR plain."]))
      for query in [
        "\"quoted\"", "a*b", "NEAR(x y)", "x OR y", "(parens)", "-minus", "text:column", "\"", "\"\"\" OR \"", "*", "a AND b", "NOT", "col:\"x\"", "{text}: lamp", "^lamp",
      ] {
        _ = try await searched.search.search(query)
      }
      #expect(try await passages("\"quoted\"", in: searched).count == 1)
      #expect(try await passages("a*b", in: searched).count == 1)
      #expect(try await passages("NEAR(x y)", in: searched).count == 1)
      #expect(try await passages("x OR y", in: searched).count == 1)
      #expect(try await passages("(parens)", in: searched).count == 1)
      #expect(try await passages("text:column", in: searched).count == 1)
      #expect(try await passages("quoted OR nothing", in: searched).count == 1)
      #expect(try await passages("lamp OR", in: searched).isEmpty)
    }
  }

  @Test func shouldRefuseAnEmptyQueryAndCapAnOversizedOne() async throws {
    try await SearchHarness.with { searched in
      for text in ["", "   ", "\n\t", "\u{0000}"] {
        await #expect(throws: SearchIndexError.self) { try await searched.search.search(text) }
      }
      try await searched.add(.searchable(latin))
      let long = String(repeating: "lamp ", count: 40)
      #expect(try await searched.search.search(long).query == "lamp")
      #expect(try SearchQuery(String(repeating: "x", count: 1_000)).text.count == SearchQuery.maximumLength)
      #expect(try SearchQuery("a b c d e f g h i j k").terms.count == SearchQuery.maximumTerms)
    }
  }

  @Test func shouldReturnNothingBeforeAnythingIsIndexedAndAfterAClear() async throws {
    try await SearchHarness.with { searched in
      try await searched.harness.add(.searchable(latin))
      #expect(try await passages("lamp", in: searched).isEmpty)
      try await searched.index.rebuild(from: searched.harness.reads)
      #expect(try await passages("lamp", in: searched).count == 1)
      try await searched.index.clear()
      #expect(try await passages("lamp", in: searched).isEmpty)
    }
  }

  @Test func shouldIgnoreHitsOfChaptersWhoseDownloadWasRemoved() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(latin))
      _ = try await ContentRemoval.removeDownload(of: try Fixture.novel(), in: searched.harness.stores)
      #expect(try await passages("lamp", in: searched).isEmpty)
    }
  }

  @Test func shouldLimitTheNumberOfPassages() async throws {
    try await SearchHarness.with { searched in
      let paragraphs = (1...30).map { "The lamp number \($0) burned." }.joined(separator: "\n\n")
      try await searched.add(.searchable([paragraphs]))
      let results = try await searched.search.search("lamp", limit: 5)
      #expect(results.passageCount == 5)
      #expect(results.isTruncated)
    }
  }

  @Test func shouldReportTruncationWhenTheScanCapIsReachedByAShortQuery() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable([(1...30).map { "雪の夜 \($0)" }.joined(separator: "\n\n")]))
      let capped = LibrarySearch(stores: searched.harness.stores, scanLimit: 5)
      let results = try await capped.search("雪")
      #expect(results.isTruncated)
      #expect(results.passageCount <= 5)
      #expect(try await searched.search.search("雪").isTruncated == false)
    }
  }

  @Test func shouldReportTruncationWhenAMixedQueryRejectsEveryCandidate() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable([(1...30).map { "The lamp number \($0) burned." }.joined(separator: "\n\n")]))
      let capped = LibrarySearch(stores: searched.harness.stores, scanLimit: 10)
      let results = try await capped.search("lamp zq")
      #expect(results.passageCount == 0)
      #expect(results.isTruncated)
    }
  }

  @Test func shouldFindFullWidthVariantsOfAShortCaselessQuery() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(["Room １２ is open.", "Room 12 is shut."]))
      #expect(try await passages("12", in: searched).count == 2)
    }
  }

  @Test func shouldFillTheLimitFromLiveChaptersWhenRemovedOnesMatchToo() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable(id: "tide-and-tin-77aa", title: "Tide & Tin", author: nil, (1...5).map { "The lamp \($0) burned." }))
      try await searched.add(.searchable(["The lamp is lit."]))
      _ = try await ContentRemoval.removeDownload(of: try Fixture.novel("tide-and-tin-77aa"), in: searched.harness.stores)
      let results = try await searched.search.search("lamp", limit: 1)
      #expect(results.passageCount == 1)
      #expect(results.groups.first?.title == "Salt & Static")
    }
  }

  @Test func shouldReportCancellationBeforeAndDuringASearch() async throws {
    try await SearchHarness.with { searched in
      try await searched.add(.searchable([(1...200).map { "雪の夜 \($0)" }.joined(separator: "\n\n")]))
      let search = searched.search
      let early = Task { try await search.search("雪") }
      early.cancel()
      await expectCancelled { try await early.value }
      let during = Task { () throws -> SearchResults in
        while !Task.isCancelled { await Task.yield() }
        return try await search.search("雪")
      }
      during.cancel()
      await expectCancelled { try await during.value }
    }
  }
}
