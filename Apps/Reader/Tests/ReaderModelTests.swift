import CoreGraphics
import Foundation
import ReaderCore
import SwiftUI
import Testing

@testable import Reader

nonisolated struct FixedOrdering: ChapterOrdering {
  let order: [ChapterID]

  func chapterIDs(for novel: NovelID) async throws -> [ChapterID]? { order }
}

actor RecordingProgressSink: ReadingProgressSink {
  private(set) var positions: [ReadingPosition] = []
  private(set) var flushes = 0
  private let failure: LibraryError?

  init(failing failure: LibraryError? = nil) {
    self.failure = failure
  }

  func record(_ position: ReadingPosition, at time: TimeInterval) async throws(LibraryError) {
    if let failure { throw failure }
    positions.append(position)
  }

  func flush() async throws(LibraryError) {
    flushes += 1
  }
}

@MainActor
@Suite("ReaderModel", TestTimeLimit.standard)
struct ReaderModelTests {
  private static let chapters = [
    FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained.\n\nThe stair was glass."),
    FixtureChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed.\n\nShe stopped."),
    FixtureChapter(id: "c3", number: 3, title: "The Landing", text: "Then the door."),
  ]

  private static let pagedChapters = [
    FixtureChapter(id: "c1", number: 1, title: "Arrival", text: (1...40).map { "Paragraph \($0) of the rain on the glass stair." }.joined(separator: "\n\n")),
    FixtureChapter(id: "c2", number: 2, title: "The Stair", text: "She climbed.\n\nShe stopped."),
    FixtureChapter(id: "c3", number: 3, title: "The Landing", text: "Then the door."),
  ]

  private func model(
    _ harness: LibraryHarness, request: ReaderRequest? = nil, onDevice: Bool = true, chapters: [FixtureChapter] = Self.chapters,
    sink: RecordingProgressSink = RecordingProgressSink(), policy: ProgressPolicy = .standard
  ) async throws -> ReaderModel {
    let package = try LibraryHarness.package(chapters: chapters)
    try await harness.add(package)
    let context = ReaderContext(
      library: harness.library(onDevice: onDevice ? [package.novel] : []), content: harness.content, preferences: ReaderPreferences(defaults: harness.defaults),
      clock: { Date(timeIntervalSince1970: 1_800_000_000) }, policy: policy, progress: { _ in sink })
    return ReaderModel(request: request ?? ReaderRequest(novel: package.novel), context: context)
  }

  private static func chapter(_ id: String) throws -> ChapterID {
    try #require(ChapterID(id))
  }

  private static let pagedStyle = ChapterStyle(
    appearance: ReadingAppearance(mode: .paged), baseSize: 17, direction: .ltr, language: nil, palette: ReaderPalette.resolve(.paper, scheme: .light, increasedContrast: false))

  private struct ShownPages {
    let rendered: RenderedChapter
    let pages: ChapterPages
    let index: Int
  }

  private func showPages(of model: ReaderModel, size: CGSize = CGSize(width: 320, height: 240)) async throws -> ShownPages {
    let chapter = try #require(model.position?.chapter)
    let info = try #require(model.book?.info(chapter))
    let key = PageKey(chapter: chapter, sha256: info.sha256, style: Self.pagedStyle, size: size)
    let rendered = try #require(await model.render(chapter, style: Self.pagedStyle))
    let pages = try #require(await model.pagination.pages(for: rendered, key: key))
    let index = try #require(model.paginated(rendered, pages: pages))
    return ShownPages(rendered: rendered, pages: pages, index: index)
  }

  @Test("should open a novel with no saved place at the start of its first chapter")
  func shouldOpenAtStart() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)

    await model.load()

    #expect(model.phase == .ready)
    #expect(model.position?.chapter == (try Self.chapter("c1")))
    #expect(model.position?.fraction == .start)
    #expect(model.book?.chapters.map(\.number) == [1, 2, 3])
    #expect(model.previousChapter == nil)
    #expect(model.nextChapter?.number == 2)
  }

  @Test("should open at the place it was asked for and highlight the search words there")
  func shouldOpenAtRequestedPlace() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let novel = try LibraryHarness.novel("glass-stair")
    let anchor = ReadingAnchor(chapter: try Self.chapter("c2"), fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 1, paragraphHash: nil)
    let model = try await model(harness, request: ReaderRequest(novel: novel, anchor: anchor, highlight: "stopped"))

    await model.load()

    #expect(model.position?.chapter == (try Self.chapter("c2")))
    #expect(model.position?.paragraphIndex == 1)
    #expect(model.highlight?.query == "stopped")
    #expect(model.navigation?.anchor == model.position)
  }

  @Test("should fall back to the first chapter when the asked chapter is not in the novel")
  func shouldFallBackFromUnknownChapter() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let novel = try LibraryHarness.novel("glass-stair")
    let anchor = ReadingAnchor(chapter: try Self.chapter("gone"), fraction: .start, paragraphIndex: 0, paragraphHash: nil)
    let model = try await model(harness, request: ReaderRequest(novel: novel, anchor: anchor))

    await model.load()

    #expect(model.position?.chapter == (try Self.chapter("c1")))
  }

  @Test("should say a novel without content on this device is not here")
  func shouldReportNotOnDevice() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package(chapters: Self.chapters)
    let context = ReaderContext(library: harness.library(), content: harness.content, preferences: ReaderPreferences(defaults: harness.defaults))
    let model = ReaderModel(request: ReaderRequest(novel: package.novel), context: context)

    await model.load()

    #expect(model.phase == .notOnDevice)
  }

  @Test("should read and parse a chapter once and keep it")
  func shouldLoadChapter() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()

    let load = await model.chapter(try Self.chapter("c2"))

    let source = try #require(load?.source)
    #expect(source.number == 2)
    #expect(source.document.paragraphs.count == 2)
    #expect(model.loads[try Self.chapter("c2")]?.source != nil)
  }

  @Test("should hand every settled place to the recorder and flush on leaving")
  func shouldRecordSettledPlaces() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let model = try await model(harness, sink: sink)
    await model.load()
    let anchor = ReadingAnchor(chapter: try Self.chapter("c2"), fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 1, paragraphHash: nil)

    model.userMoved()
    model.didSettle(at: anchor, reachedEnd: false)
    await model.flush()

    let positions = await sink.positions
    #expect(positions.suffix(2) == [anchor.position, anchor.position])
    #expect(await sink.flushes == 1)
    #expect(model.currentChapter?.number == 2)
  }

  @Test("should stop recording and say so once the novel has left the library")
  func shouldStopRecordingOutsideLibrary() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let novel = try LibraryHarness.novel("glass-stair")
    let sink = RecordingProgressSink(failing: .notInLibrary(novel))
    let model = try await model(harness, sink: sink)
    await model.load()
    let anchor = ReadingAnchor(chapter: try Self.chapter("c1"), fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 1, paragraphHash: nil)

    model.userMoved()
    model.didSettle(at: anchor, reachedEnd: false)
    await model.flush()

    #expect(model.failure != nil)
    model.failure = nil
    model.didSettle(at: anchor, reachedEnd: false)
    await model.flush()
    #expect(model.failure == nil)
  }

  @Test("should move to the chapter a place on the scrubber falls in")
  func shouldScrub() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()

    await model.scrub(to: 0.7)

    #expect(model.position?.chapter == (try Self.chapter("c3")))
    #expect(model.navigation?.anchor.chapter == (try Self.chapter("c3")))
  }

  @Test("should add a bookmark at the current place and list it")
  func shouldAddBookmark() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()
    let observing = Task { await model.observeDetail() }
    defer { observing.cancel() }

    await model.addBookmark(note: "  The glass  ")

    try await LibraryHarness.eventually { !model.bookmarks.isEmpty }
    let bookmark = try #require(model.bookmarks.first)
    #expect(bookmark.note == "The glass")
    #expect(bookmark.chapter == (try Self.chapter("c1")))
    #expect(model.isAvailable(bookmark))

    await model.removeBookmark(bookmark)

    try await LibraryHarness.eventually { model.bookmarks.isEmpty }
  }

  @Test("should save an appearance change only when committed and put back the saved one on cancel")
  func shouldCommitOrRevertAppearance() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    let saved = model.appearance

    model.appearance.theme = .black
    model.revertAppearance(to: saved, scope: .everyNovel)

    #expect(model.appearance == saved)
    #expect(ReaderPreferences(defaults: harness.defaults).appearance.theme == saved.theme)

    model.appearance.theme = .paper
    model.appearanceScope = .thisNovel
    model.commitAppearance()

    let preferences = ReaderPreferences(defaults: harness.defaults)
    #expect(preferences.appearance(for: model.novel).theme == .paper)
    #expect(preferences.appearance.theme == saved.theme)
  }

  @Test("should show the tap zone hint once per device")
  func shouldShowHintOnce() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    #expect(model.showsTapZoneHint)

    model.dismissTapZoneHint()

    let again = ReaderModel(request: model.request, context: model.context)
    #expect(!again.showsTapZoneHint)
  }

  @Test("should show a place reached by opening or jumping without keeping it until the reader moves")
  func shouldNotRecordBeforeUserMove() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let novel = try LibraryHarness.novel("glass-stair")
    let hit = ReadingAnchor(chapter: try Self.chapter("c3"), fraction: .start, paragraphIndex: 0, paragraphHash: nil)
    let model = try await model(harness, request: ReaderRequest(novel: novel, anchor: hit, highlight: "door"), sink: sink)
    await model.load()

    model.didSettle(at: hit, reachedEnd: true)
    await model.flush()

    #expect(await sink.positions.isEmpty)
    #expect(await sink.flushes == 1)
    #expect(model.position == hit)
    #expect(model.finish == nil)

    model.userMoved()
    await model.flush()

    #expect(await sink.positions == [hit.position, hit.position])

    await model.goToChapter(try Self.chapter("c1"))
    model.didSettle(at: try #require(model.position), reachedEnd: false)
    await model.flush()
    #expect(await sink.positions.count == 2)
  }

  @Test("should show the first page and keep each chapter turned into by reading, through a one-page last chapter")
  func shouldRecordPagedChapterTurns() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let model = try await model(harness, chapters: Self.pagedChapters, sink: sink)
    await model.load()
    let observing = Task { await model.observeDetail() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.item != nil }
    let (c1, c2, c3) = (try Self.chapter("c1"), try Self.chapter("c2"), try Self.chapter("c3"))

    let first = try await showPages(of: model)
    #expect(first.index == 0)
    #expect(first.pages.count > 1)
    #expect(model.position?.chapter == c1)
    #expect(await sink.positions.isEmpty)

    await model.turnPage(to: .page(1), of: first.rendered, pages: first.pages)
    await model.turnPage(to: .next, of: first.rendered, pages: first.pages)
    let second = try await showPages(of: model)
    await model.turnPage(to: .next, of: second.rendered, pages: second.pages)
    let last = try await showPages(of: model)
    await model.flush()

    let chapters = await sink.positions.map(\.chapter)
    #expect(Array(chapters.prefix(2)) == [c1, c1])
    #expect(chapters.contains(c2))
    #expect(chapters.last == c3)
    #expect(last.pages.count == 1)
    #expect(model.reachedChapterEnd)
    #expect(model.finish == .caughtUp(canFollow: false))
  }

  @Test("should open the last page again after a relaunch on it")
  func shouldReopenTheLastPage() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness, chapters: Self.pagedChapters)
    await model.load()
    let first = try await showPages(of: model)
    let last = first.pages.count - 1
    await model.turnPage(to: .page(last), of: first.rendered, pages: first.pages)
    let place = try #require(model.position)

    let request = ReaderRequest(novel: model.novel, anchor: ReadingAnchor(position: place.position))
    let again = ReaderModel(request: request, context: model.context)
    again.appearance.mode = .paged
    await again.load()

    #expect(last > 0)
    #expect(try await showPages(of: again).index == last)
  }

  @Test("should open a search hit on the page that shows the words found")
  func shouldOpenTheHitPage() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let long = (1...400).map { "word\($0)" }.joined(separator: " ") + " lantern"
    let chapters = [FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "It rained.\n\n\(long)")]
    let novel = try LibraryHarness.novel("glass-stair")
    let hit = ReadingAnchor(chapter: try Self.chapter("c1"), fraction: .end, paragraphIndex: 1, paragraphHash: nil)
    let model = try await model(harness, request: ReaderRequest(novel: novel, anchor: hit, highlight: "lantern"), chapters: chapters)
    await model.load()

    let shown = try await showPages(of: model)

    let page = (shown.rendered.text.string as NSString).substring(with: shown.pages.ranges[shown.index])
    #expect(shown.index > 0)
    #expect(page.contains("lantern"))
  }

  @Test("should show a page again after a theme change or a resize without counting it as the reader moving")
  func shouldNotRecordRepagination() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let novel = try LibraryHarness.novel("glass-stair")
    let hit = ReadingAnchor(chapter: try Self.chapter("c1"), fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 20, paragraphHash: nil)
    let model = try await model(harness, request: ReaderRequest(novel: novel, anchor: hit), chapters: Self.pagedChapters, sink: sink)
    await model.load()

    let shown = try await showPages(of: model)
    let resized = try await showPages(of: model, size: CGSize(width: 400, height: 300))
    await model.flush()

    #expect(shown.index > 0)
    #expect(resized.index > 0)
    #expect(model.intent == .opened)
    #expect(await sink.positions.isEmpty)
  }

  @Test("should keep a place picked on the scrubber only once the reader stays, so dragging to the end does not finish the book")
  func shouldKeepScrubbedPlaceAfterDwell() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let model = try await model(harness, chapters: Self.pagedChapters, sink: sink, policy: ProgressPolicy(dwellSeconds: 0))
    await model.load()
    let observing = Task { await model.observeDetail() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.item != nil }

    await model.scrub(to: 1)
    _ = try await showPages(of: model)
    await model.flush()

    #expect(model.intent == .chosen)
    #expect(model.finish == nil)
    #expect(await sink.positions.isEmpty)

    try await LibraryHarness.eventually { model.intent == .reading }
    await model.flush()

    #expect(await sink.positions.last?.chapter == (try Self.chapter("c3")))
    #expect(model.finish == .caughtUp(canFollow: false))
  }

  @Test("should keep a chapter picked with the chapter buttons only once the reader stays there")
  func shouldKeepChosenChapterAfterDwell() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let model = try await model(harness, chapters: Self.pagedChapters, sink: sink, policy: ProgressPolicy(dwellSeconds: 0))
    await model.load()

    await model.goToNextChapter(intent: .chosen)
    _ = try await showPages(of: model)
    #expect(await sink.positions.isEmpty)

    try await LibraryHarness.eventually { model.intent == .reading }
    await model.flush()
    #expect(await sink.positions.last?.chapter == (try Self.chapter("c2")))
  }

  @Test("should not keep a place opened from Contents or a bookmark however long it stays shown")
  func shouldNotKeepOpenedPlaceAfterDwell() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let sink = RecordingProgressSink()
    let model = try await model(harness, chapters: Self.pagedChapters, sink: sink, policy: ProgressPolicy(dwellSeconds: 0))
    await model.load()

    await model.goToChapter(try Self.chapter("c3"))
    _ = try await showPages(of: model)
    try await Task.sleep(for: .milliseconds(600))
    await model.flush()

    #expect(model.intent == .opened)
    #expect(await sink.positions.isEmpty)
  }

  @Test("should report a recording failure once a session")
  func shouldReportFailureOnce() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness, sink: RecordingProgressSink(failing: .invalidName))
    await model.load()
    let anchor = ReadingAnchor(chapter: try Self.chapter("c1"), fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 1, paragraphHash: nil)
    model.userMoved()

    model.didSettle(at: anchor, reachedEnd: false)
    await model.flush()
    #expect(model.failure != nil)
    model.failure = nil
    model.didSettle(at: anchor, reachedEnd: false)
    await model.flush()

    #expect(model.failure == nil)
  }

  @Test("should move with the newest jump when two overlap")
  func shouldKeepNewestJump() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()

    let (c2, c3) = (try Self.chapter("c2"), try Self.chapter("c3"))

    let older = Task { await model.goToChapter(c3) }
    await Task.yield()
    await model.goToChapter(c2)
    await older.value

    #expect(model.position?.chapter == c2)
    #expect(model.navigation?.anchor.chapter == c2)
    #expect(model.window?.chapters == [c2])
  }

  @Test("should change the chapters shown together with the place it moves to")
  func shouldMoveWindowWithNavigation() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    let (c1, c2, c3) = (try Self.chapter("c1"), try Self.chapter("c2"), try Self.chapter("c3"))
    await model.load()
    #expect(model.window?.chapters == [c1])

    await model.extend(forward: true)
    #expect(model.window?.chapters == [c1, c2])
    await model.goToChapter(c2)
    #expect(model.window?.chapters == [c1, c2])
    await model.goToChapter(c3)
    #expect(model.window?.chapters == [c3])

    model.appearance.mode = .chapter
    await model.extend(forward: false)
    #expect(model.window?.chapters == [c3])
  }

  @Test("should never trim the chapter being read out of the continuous text, however short the chapters after it")
  func shouldKeepReadingChapterInWindow() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let chapters = Self.chapters + [FixtureChapter(id: "c4", number: 4, title: "The Door", text: "It opened.")]
    let model = try await model(harness, chapters: chapters)
    let (c1, c2, c3, c4) = (try Self.chapter("c1"), try Self.chapter("c2"), try Self.chapter("c3"), try Self.chapter("c4"))
    await model.load()

    for _ in 0..<3 { await model.extend(forward: true) }
    #expect(model.window?.chapters == [c1, c2, c3])

    model.didSettle(at: ReadingAnchor(chapter: c2, fraction: .start, paragraphIndex: 0, paragraphHash: nil), reachedEnd: false)
    await model.extend(forward: true)
    #expect(model.window?.chapters == [c2, c3, c4])
    await model.extend(forward: false)
    #expect(model.window?.chapters == [c1, c2, c3])
  }

  @Test("should drop an extension that finishes after a jump moved the reader elsewhere")
  func shouldDropStaleExtension() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()

    let c3 = try Self.chapter("c3")

    let extending = Task { await model.extend(forward: true) }
    await Task.yield()
    await model.goToChapter(c3)
    await extending.value

    #expect(model.window?.chapters == [c3])
  }

  @Test("should reopen the same place in a new mode without counting it as a move")
  func shouldKeepPlaceAcrossModes() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()
    let place = ReadingAnchor(chapter: try Self.chapter("c2"), fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 1, paragraphHash: nil)
    model.didSettle(at: place, reachedEnd: false)
    let before = model.navigation?.id

    model.appearance.mode = .paged
    model.modeChanged()

    #expect(model.navigation?.anchor == place)
    #expect(model.navigation?.id != before)
    #expect(model.intent == .opened)
    #expect(model.window?.chapters == [try Self.chapter("c2")])
  }

  @Test("should start at the chosen place, then this device's place, then the newest place, then the first chapter")
  func shouldOrderStartPlaces() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let package = try LibraryHarness.package(chapters: Self.chapters)
    try await harness.add(package)
    let book = ReaderBook(novel: package.novel, listing: try await harness.content.listing(of: package.novel))
    let (c1, c2, c3) = (try Self.chapter("c1"), try Self.chapter("c2"), try Self.chapter("c3"))
    let own = UUID()
    func row(_ chapter: ChapterID, device: UUID, at millis: Int64) -> ReadingProgressRecord {
      ReadingProgressRecord(
        novel: package.novel, device: device, position: ReadingPosition(chapter: chapter, fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 1),
        furthest: FurthestPosition(chapter: chapter, fraction: ReadingFraction(clamping: 0.5)), updatedAtMillis: millis, deviceName: "Test")
    }
    let progress = MergedProgress.merge(rows: [row(c2, device: own, at: 1), row(c3, device: UUID(), at: 2)], chapterOrder: book.order)
    let chosen = ReadingAnchor(chapter: c1, fraction: ReadingFraction(clamping: 0.25), paragraphIndex: 0, paragraphHash: nil)
    let unknown = ReadingAnchor(chapter: try Self.chapter("gone"), fraction: .start, paragraphIndex: 0, paragraphHash: nil)

    #expect(ReaderModel.startAnchor(request: ReaderRequest(novel: package.novel, anchor: chosen), book: book, progress: progress, device: own) == chosen)
    #expect(ReaderModel.startAnchor(request: ReaderRequest(novel: package.novel, anchor: unknown), book: book, progress: progress, device: own)?.chapter == c2)
    #expect(ReaderModel.startAnchor(request: ReaderRequest(novel: package.novel), book: book, progress: progress, device: UUID())?.chapter == c3)
    #expect(ReaderModel.startAnchor(request: ReaderRequest(novel: package.novel), book: book, progress: nil, device: own)?.chapter == c1)
  }

  private struct ConflictSetup {
    let local: ReaderLibrary
    let novel: NovelID
    let policy: ProgressPolicy
    let remote: @MainActor (Int, TimeInterval) async throws -> Void
  }

  private func conflict(_ harness: LibraryHarness, remoteAt remoteSeconds: TimeInterval) async throws -> ConflictSetup {
    let extra = (4...6).map { FixtureChapter(id: "c\($0)", number: $0, title: "Part \($0)", text: "It opened.") }
    let package = try LibraryHarness.package(chapters: Self.chapters + extra)
    try await harness.add(package)
    let order = try (1...6).map { try Self.chapter("c\($0)") }
    let policy = ProgressPolicy(dwellSeconds: 0)
    func write(_ device: DeviceID, chapter: Int, at seconds: TimeInterval) async throws {
      let library = ReaderLibrary(
        stores: harness.stores, device: device, clock: { Date(timeIntervalSince1970: seconds) }, presence: FixedPresence(novels: [package.novel]),
        ordering: FixedOrdering(order: order), policy: policy)
      let recorder = library.recorder(for: package.novel)
      try await recorder.record(position: ReadingPosition(chapter: order[chapter - 1], fraction: ReadingFraction(clamping: 0.5), paragraphIndex: 0), at: 0)
      try await recorder.flush()
    }
    let device = DeviceID(id: UUID(), name: "iPhone")
    let remote = DeviceID(id: UUID(), name: "iPad")
    try await write(device, chapter: 1, at: 1_800_000_000)
    try await write(remote, chapter: 3, at: remoteSeconds)
    let local = ReaderLibrary(
      stores: harness.stores, device: device, clock: { Date(timeIntervalSince1970: 1_800_000_000) }, presence: FixedPresence(novels: [package.novel]),
      ordering: FixedOrdering(order: order), policy: policy)
    return ConflictSetup(local: local, novel: package.novel, policy: policy) { chapter, seconds in try await write(remote, chapter: chapter, at: seconds) }
  }

  private func conflictModel(_ harness: LibraryHarness, _ setup: ConflictSetup, openedAt seconds: TimeInterval, anchor: ReadingAnchor? = nil) -> ReaderModel {
    let context = ReaderContext(
      library: setup.local, content: harness.content, preferences: ReaderPreferences(defaults: harness.defaults), clock: { Date(timeIntervalSince1970: seconds) },
      policy: setup.policy, progress: { _ in RecordingProgressSink() })
    return ReaderModel(request: ReaderRequest(novel: setup.novel, anchor: anchor), context: context)
  }

  @Test("should offer another device's place two chapters ahead, move there on Jump, and not ask again")
  func shouldPromptForConflict() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let setup = try await conflict(harness, remoteAt: 1_800_000_100)
    let model = conflictModel(harness, setup, openedAt: 1_800_000_000)
    await model.load()
    let observing = Task { await model.observeConflicts() }
    defer { observing.cancel() }

    try await LibraryHarness.eventually { model.conflict != nil }
    let prompt = try #require(model.conflict)
    #expect(prompt.remoteChapterNumber == 3)
    #expect(prompt.localChapterNumber == 1)
    #expect(prompt.deviceName == "iPad")

    await model.answer(prompt, jump: true)

    #expect(model.position?.chapter == (try Self.chapter("c3")))
    model.didSettle(at: ReadingAnchor(chapter: try Self.chapter("c1"), fraction: .start, paragraphIndex: 0, paragraphHash: nil), reachedEnd: false)
    #expect(model.conflict == nil)
  }

  @Test("should not offer a place another device saved before this reader was opened at a chosen place")
  func shouldStayQuietForOlderPlaces() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let setup = try await conflict(harness, remoteAt: 1_800_000_100)
    let chosen = ReadingAnchor(chapter: try Self.chapter("c1"), fraction: .start, paragraphIndex: 0, paragraphHash: nil)
    let model = conflictModel(harness, setup, openedAt: 1_800_000_200, anchor: chosen)
    await model.load()
    let observing = Task { await model.observeConflicts() }
    defer { observing.cancel() }

    try await LibraryHarness.eventually { model.latestConflict != nil }

    #expect(model.latestConflict?.remote.deviceName == "iPad")
    #expect(model.conflict == nil)
  }

  @Test("should not ask again about a device after Stay until it reads on by more than a chapter")
  func shouldStayQuietAfterStay() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let setup = try await conflict(harness, remoteAt: 1_800_000_100)
    let model = conflictModel(harness, setup, openedAt: 1_800_000_000)
    await model.load()
    let observing = Task { await model.observeConflicts() }
    defer { observing.cancel() }
    try await LibraryHarness.eventually { model.conflict != nil }

    await model.answer(try #require(model.conflict), jump: false)
    try await setup.remote(4, 1_800_000_200)
    try await LibraryHarness.eventually { model.latestConflict?.remote.position.chapter == (try? Self.chapter("c4")) }

    #expect(model.conflict == nil)
    #expect(model.position?.chapter == (try Self.chapter("c1")))

    try await setup.remote(6, 1_800_000_300)
    try await LibraryHarness.eventually { model.conflict != nil }
    #expect(model.conflict?.remoteChapterNumber == 6)
  }

  @Test("should return to the same paragraph after the novel's text is revised")
  func shouldRelocateAfterRevision() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()
    let observing = Task { await model.observeDetail() }
    defer { observing.cancel() }
    let c1 = try Self.chapter("c1")
    let source = try #require(await model.chapter(c1)?.source)
    await model.go(to: ReadingAnchor(chapter: c1, paragraphIndex: 1, in: source.document))
    #expect(model.position?.paragraphIndex == 1)

    var revised = Self.chapters
    revised[0] = FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "A new opening.\n\nIt rained.\n\nThe stair was glass.")
    try await harness.add(try LibraryHarness.package(revision: "r2", chapters: revised))

    try await LibraryHarness.eventually { model.position?.paragraphIndex == 2 }
    #expect(model.position?.chapter == c1)
    #expect(model.book?.revision == "r2")
  }

  @Test("should replace a revised chapter in the continuous text and place the reader in the new text")
  func shouldShowRevisedChapter() async throws {
    let harness = try LibraryHarness()
    defer { harness.tearDown() }
    let model = try await model(harness)
    await model.load()
    let observing = Task { await model.observeDetail() }
    defer { observing.cancel() }
    let c1 = try Self.chapter("c1")
    let source = try #require(await model.chapter(c1)?.source)
    await model.go(to: ReadingAnchor(chapter: c1, paragraphIndex: 1, in: source.document))
    model.userMoved()
    let before = model.versions(of: [c1])

    var revised = Self.chapters
    revised[0] = FixtureChapter(id: "c1", number: 1, title: "Arrival", text: "A new opening.\n\nIt rained.\n\nThe stair was glass.")
    try await harness.add(try LibraryHarness.package(revision: "r2", chapters: revised))
    try await LibraryHarness.eventually { model.position?.paragraphIndex == 2 }

    #expect(model.versions(of: [c1]) != before)
    #expect(model.intent == .reading)
    let rendered = try #require(await model.render(c1, style: Self.pagedStyle))
    #expect(rendered.text.string.contains("A new opening."))
    var joined = JoinedChapters()
    _ = joined.append(rendered)
    var placement = ScrollPlacement()
    placement.receive(model.navigation)
    let target = try #require(placement.target(in: joined))
    let paragraph = try #require(rendered.spans.index(containing: target.offset))
    #expect((rendered.text.string as NSString).substring(with: rendered.spans.paragraphs[paragraph].range) == "The stair was glass.")
  }
}
