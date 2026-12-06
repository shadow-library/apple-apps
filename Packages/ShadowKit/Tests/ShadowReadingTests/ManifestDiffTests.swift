import Testing

@testable import ShadowReading

@Suite("Manifest diff", TestTimeLimit.quick)
struct ManifestDiffTests {
  private func incoming(_ id: String?, _ number: Int, _ sha: String?, bytes: Int = 10) -> IncomingChapter {
    IncomingChapter(id: id, number: number, sha256: sha, bytes: bytes)
  }

  private func stored(_ id: String?, _ number: Int, _ sha: String) -> StoredChapter {
    StoredChapter(id: id, number: number, sha256: sha)
  }

  @Test func shouldSortChaptersIntoNewChangedRemovedAndSameById() {
    let diff = ManifestDiff(
      incoming: [incoming("a", 1, "h1"), incoming("b", 2, "h2x", bytes: 20), incoming("d", 3, "h4", bytes: 30)],
      stored: [stored("a", 1, "h1"), stored("b", 2, "h2"), stored("c", 3, "h3")])
    #expect(diff.chapters.map(\.change) == [.same, .changed, .new, .removed])
    #expect(diff.sameCount == 1 && diff.changedCount == 1 && diff.newCount == 1 && diff.removedCount == 1)
    #expect(diff.bytesToStore == 50)
    #expect(!diff.usesNumberIdentity)
    #expect(diff.hasChanges)
  }

  @Test func shouldReportNoChangesForAnIdenticalFile() {
    let diff = ManifestDiff(incoming: [incoming("a", 1, "H1")], stored: [stored("a", 1, "h1")])
    #expect(!diff.hasChanges)
    #expect(diff.bytesToStore == 0)
  }

  @Test func shouldFallBackToNumberIdentityAndWarnWhenIdsAreMissing() {
    let diff = ManifestDiff(incoming: [incoming(nil, 1, "h1"), incoming(nil, 2, "new")], stored: [stored(nil, 1, "h1"), stored(nil, 2, "old"), stored(nil, 3, "h3")])
    #expect(diff.chapters.map(\.change) == [.same, .changed, .removed])
    #expect(diff.usesNumberIdentity)
    #expect(diff.chapters.first?.matchedByNumber == true)
  }

  @Test func shouldMatchAnIdlessStoredChapterByNumberWhenTheFileGainsIds() {
    let diff = ManifestDiff(incoming: [incoming("a", 1, "h1")], stored: [stored(nil, 1, "h1")])
    #expect(diff.chapters.map(\.change) == [.same])
    #expect(diff.usesNumberIdentity)
  }

  @Test func shouldNotMatchByNumberWhenBothSidesHaveDifferentIds() {
    let diff = ManifestDiff(incoming: [incoming("b", 1, "h1")], stored: [stored("a", 1, "h1")])
    #expect(diff.chapters.map(\.change) == [.new, .removed])
    #expect(!diff.usesNumberIdentity)
  }

  @Test func shouldKeepAReorderedChapterSameAndCountItRenumbered() {
    let diff = ManifestDiff(incoming: [incoming("b", 1, "h2"), incoming("a", 2, "h1")], stored: [stored("a", 1, "h1"), stored("b", 2, "h2")])
    #expect(diff.chapters.map(\.change) == [.same, .same])
    #expect(diff.renumberedCount == 2)
  }

  @Test func shouldTreatAChapterWithoutAHashAsChangedAndCountItUnverified() {
    let diff = ManifestDiff(incoming: [incoming("a", 1, nil)], stored: [stored("a", 1, "h1")])
    #expect(diff.chapters.map(\.change) == [.changed])
    #expect(diff.unverifiedCount == 1)
  }

  @Test func shouldMatchAStoredChapterOnlyOnceWhenIdsRepeat() {
    let diff = ManifestDiff(incoming: [incoming("a", 1, "h1"), incoming("a", 2, "h1")], stored: [stored("a", 1, "h1")])
    #expect(diff.chapters.map(\.change) == [.same, .new])
  }

  @Test func shouldTakeSizesFromTheCallerByFileAndCountMissingOnesAsZero() {
    let manifest = ReadingManifest(
      generatedAt: "t", novel: .init(id: "n", title: "T"),
      chapters: [
        .init(number: 1, title: "A", file: "chapters/0001.md", wordCount: 1, id: "a", sha256: "h1"),
        .init(number: 2, title: "B", file: "chapters/0002.md", wordCount: 1, id: "b", sha256: "h2"),
      ])
    let diff = ManifestDiff(manifest: manifest, stored: [], sizes: ["chapters/0001.md": 40])
    #expect(diff.newCount == 2)
    #expect(diff.bytesToStore == 40)
  }

  @Test func shouldDiffAnEmptyStoreAndAnEmptyFile() {
    #expect(ManifestDiff(incoming: [], stored: []).chapters.isEmpty)
    #expect(ManifestDiff(incoming: [], stored: [stored("a", 1, "h")]).removedCount == 1)
  }

  @Test func shouldLetAnIdCarryingChapterClaimItsStoredChapterBeforeAnIdlessOneMatchesByNumber() {
    let diff = ManifestDiff(incoming: [incoming(nil, 1, "x"), incoming("a", 2, "h1")], stored: [stored("a", 1, "h1")])
    #expect(diff.chapters.map(\.change) == [.new, .same])
    #expect(diff.chapters[1].matchedByNumber == false)
    #expect(diff.removedCount == 0)
  }

  @Test func shouldCountARenumberedChapterWhetherItIsSameOrChanged() {
    let diff = ManifestDiff(incoming: [incoming("a", 2, "h1"), incoming("b", 1, "new")], stored: [stored("a", 1, "h1"), stored("b", 2, "old")])
    #expect(diff.chapters.map(\.change) == [.same, .changed])
    #expect(diff.renumberedCount == 2)
  }

  @Test func shouldMatchByNumberAgainstTheFirstStoredChapterWhenNumbersRepeat() {
    let diff = ManifestDiff(incoming: [incoming(nil, 1, "h2")], stored: [stored(nil, 1, "h1"), stored(nil, 1, "h2")])
    #expect(diff.chapters.map(\.change) == [.changed, .removed])
    #expect(diff.chapters.first?.stored?.sha256 == "h1")
  }
}
