import Foundation
import Observation
import ReaderCore
import ShadowAppShell
import ShadowReading

nonisolated struct ReaderChapterInfo: Equatable, Identifiable, Sendable {
  let id: ChapterID
  let number: Int
  let title: String
  let sha256: ContentDigest
  let words: Int
  let isInSource: Bool

  init(_ chapter: ContentChapter) {
    id = chapter.record.chapter
    number = chapter.record.number
    title = chapter.record.title
    sha256 = chapter.record.sha256
    words = chapter.record.words
    isInSource = chapter.isInSource
  }
}

nonisolated struct ReaderBook: Equatable, Sendable {
  let novel: NovelID
  let title: String
  let revision: String?
  let direction: TextDirection
  let language: String?
  let chapters: [ReaderChapterInfo]
  let images: [BookImageRecord]
  let scale: ScrubberScale

  init(novel: NovelID, listing: ContentListing) {
    self.novel = novel
    title = listing.book?.title ?? ""
    revision = listing.book?.revision
    direction = ChapterStyle.direction(of: listing.book)
    language = listing.book?.language
    chapters = listing.chapters.map(ReaderChapterInfo.init)
    images = listing.images
    scale = ScrubberScale(weights: chapters.map(\.words))
  }

  var order: [ChapterID] { chapters.map(\.id) }
  var numbers: [ChapterID: Int] { Dictionary(chapters.map { ($0.id, $0.number) }, uniquingKeysWith: { first, _ in first }) }

  func index(of chapter: ChapterID) -> Int? { chapters.firstIndex { $0.id == chapter } }
  func info(_ chapter: ChapterID) -> ReaderChapterInfo? { index(of: chapter).map { chapters[$0] } }

  func neighbour(of chapter: ChapterID, by step: Int) -> ReaderChapterInfo? {
    guard let index = index(of: chapter), chapters.indices.contains(index + step) else { return nil }
    return chapters[index + step]
  }
}

enum ReaderPhase: Equatable {
  case loading
  case ready
  case notOnDevice
  case empty
  case failed(PresentedError)
}

enum ChapterLoad {
  case loaded(ChapterSource)
  case failed(PresentedError)

  var source: ChapterSource? {
    guard case .loaded(let source) = self else { return nil }
    return source
  }
}

nonisolated struct ReaderNavigation: Equatable, Sendable {
  let anchor: ReadingAnchor
  let id = UUID()
}

struct ReaderHighlight: Equatable {
  let chapter: ChapterID
  let paragraphIndex: Int
  let query: String
  let id = UUID()
}

/// How the reader reached the place shown. A place opened for them (a search hit, a bookmark, Contents, another device's place) is kept only once they
/// move on their own; one they picked from the controls (the scrubber, the chapter buttons) once they stay there; one they read their way to at once.
nonisolated enum PlaceIntent: Equatable, Sendable {
  case opened
  case chosen
  case reading
}

struct ZoomedImage: Identifiable {
  let image: PlatformImage
  let file: PictureFile
  let label: String
  let id = UUID()
}

@MainActor
@Observable
final class ReaderModel {
  static let loadedChapterLimit = 8
  static let highlightSeconds = 2.5
  static let reducedMotionHighlightSeconds = 4.0

  let request: ReaderRequest
  private(set) var phase = ReaderPhase.loading
  private(set) var book: ReaderBook?
  private(set) var listing: ContentListing?
  var appearance: ReadingAppearance
  var appearanceScope: AppearanceScope
  private(set) var position: ReadingAnchor?
  private(set) var reachedChapterEnd = false
  private(set) var window: ContinuousWindow?
  private(set) var intent = PlaceIntent.opened
  var chrome = ReaderChrome()
  private(set) var navigation: ReaderNavigation?
  private(set) var highlight: ReaderHighlight?
  var conflict: ConflictPrompt?
  var finish: FinishPrompt?
  var pendingLink: URL?
  var zoomedImage: ZoomedImage?
  var footnote: FootnoteReference?
  var failure: PresentedError?
  var showsTapZoneHint: Bool
  private(set) var loads: [ChapterID: ChapterLoad] = [:]
  private(set) var retries = 0
  let detail = ReadObserver<NovelDetail?>()

  @ObservationIgnored let context: ReaderContext
  @ObservationIgnored let pagination = PaginationCache()
  @ObservationIgnored let renders = RenderCache()
  @ObservationIgnored private let sink: any ReadingProgressSink
  @ObservationIgnored private var writes: Task<Void, Never>?
  @ObservationIgnored private var dwell: Task<Void, Never>?
  @ObservationIgnored private var running: [ChapterID: Task<Result<ChapterSource, any Error>, Never>] = [:]
  @ObservationIgnored private var answered: [UUID: ReadingPosition] = [:]
  private(set) var latestConflict: ProgressConflict?
  @ObservationIgnored private var hasShownFinish = false
  @ObservationIgnored private var isRecording = true
  @ObservationIgnored private var hasReportedRecordingFailure = false
  @ObservationIgnored private var navigationGeneration = 0
  @ObservationIgnored private var isExtending = false
  @ObservationIgnored private var reloadedRevision: String?
  @ObservationIgnored private var openedAtMillis: Int64

  init(request: ReaderRequest, context: ReaderContext) {
    self.request = request
    self.context = context
    appearance = context.preferences.appearance(for: request.novel)
    appearanceScope = context.preferences.scope(for: request.novel)
    showsTapZoneHint = !context.preferences.hasShownTapZoneHint
    sink = context.progress(request.novel)
    openedAtMillis = Int64((context.clock().timeIntervalSince1970 * 1000).rounded())
  }

  var novel: NovelID { request.novel }
  var item: LibraryItem? { detail.state.value??.item }
  var bookmarks: [BookmarkRecord] {
    let order = book?.order ?? []
    return (detail.state.value??.bookmarks ?? []).sorted { first, second in
      let a = order.firstIndex(of: first.chapter) ?? .max
      let b = order.firstIndex(of: second.chapter) ?? .max
      return (a, first.paragraphIndex, first.createdAtMillis) < (b, second.paragraphIndex, second.createdAtMillis)
    }
  }

  /// It follows the chapter on the page, also when an earlier one is read again. Nil for a novel without a wiki.
  var wikiPlace: WikiPlace? {
    guard let listing, listing.book?.wiki != nil, let chapter = currentChapter, let first = listing.chapters.map(\.record.number).min() else { return nil }
    return WikiPlace(chapter: chapter.number, isFinished: reachedChapterEnd, first: first)
  }

  var currentChapter: ReaderChapterInfo? { position.flatMap { book?.info($0.chapter) } }
  var nextChapter: ReaderChapterInfo? { position.flatMap { book?.neighbour(of: $0.chapter, by: 1) } }
  var previousChapter: ReaderChapterInfo? { position.flatMap { book?.neighbour(of: $0.chapter, by: -1) } }

  var bookProgress: Double {
    guard let book, let position, let index = book.index(of: position.chapter) else { return 0 }
    return book.scale.value(chapter: index, fraction: position.fraction.value)
  }

  func load() async {
    phase = .loading
    do {
      let listing = try await context.content.listing(of: novel)
      guard listing.book != nil else {
        phase = .notOnDevice
        return
      }
      guard !listing.chapters.isEmpty else {
        phase = .empty
        return
      }
      let book = ReaderBook(novel: novel, listing: listing)
      self.book = book
      self.listing = listing
      let detail = try? await context.library.reads.detail(of: novel)
      guard let start = Self.startAnchor(request: request, book: book, progress: detail?.item.progress, device: context.library.device.id) else {
        phase = .empty
        return
      }
      navigationGeneration += 1
      let anchor = await relocated(start)
      intent = .opened
      show(anchor)
      if let query = request.highlight, let requested = request.anchor, requested.chapter == anchor.chapter {
        highlight = ReaderHighlight(chapter: anchor.chapter, paragraphIndex: anchor.paragraphIndex, query: query)
      }
      phase = .ready
      evaluateConflict()
    } catch {
      phase = .failed(ReaderErrors.presented(error))
    }
  }

  func observeDetail() async {
    let (reads, novel) = (context.library.reads, novel)
    await detail.run({ reads.observeDetail(of: novel) }, onValue: { value in self.detailChanged(value) })
  }

  func observeConflicts() async {
    do {
      for try await conflict in context.library.reads.observeConflict(for: novel) {
        latestConflict = conflict
        evaluateConflict()
      }
    } catch {
      return
    }
  }

  /// A chosen place wins; otherwise this device's own place, since the newest place of any device is offered through the conflict prompt instead.
  static func startAnchor(request: ReaderRequest, book: ReaderBook, progress: MergedProgress?, device: UUID) -> ReadingAnchor? {
    let known = Set(book.order)
    let own = progress?.deviceRows.first { $0.device == device }.map { ReadingAnchor(position: $0.position) }
    let candidates = [request.anchor, own, progress?.currentAnchor]
    if let anchor = candidates.lazy.compactMap({ $0 }).first(where: { known.contains($0.chapter) }) { return anchor }
    return book.chapters.first.map { ReadingAnchor(chapter: $0.id, fraction: .start, paragraphIndex: 0, paragraphHash: nil) }
  }

  func chapter(_ id: ChapterID) async -> ChapterLoad? {
    if let load = loads[id], load.source != nil { return load }
    guard let book, let info = book.info(id) else { return nil }
    let task =
      running[id]
      ?? Task { [content = context.content] in
        await Self.read(info, of: book.novel, images: book.images, content: content)
      }
    running[id] = task
    let result = await task.value
    running[id] = nil
    let load: ChapterLoad =
      switch result {
      case .success(let source): .loaded(source)
      case .failure(let error): .failed(ReaderErrors.presented(error))
      }
    loads[id] = load
    trimLoads()
    return load
  }

  @concurrent
  private static func read(_ info: ReaderChapterInfo, of novel: NovelID, images: [BookImageRecord], content: ContentReads) async -> Result<ChapterSource, any Error> {
    do {
      let markdown = try await content.markdown(of: info.id, in: novel)
      let byID = Dictionary(images.flatMap { image in image.references.map { ($0, image) } }) { first, _ in first }
      let document = try MarkdownParser(localImageIDs: Set(byID.keys)).chapter(markdown.text)
      var local = [String: ChapterImage]()
      for image in document.blocks.flatMap(\.images) {
        guard case .local(let id) = image.source, local[id] == nil, let record = byID[id], let data = try? await content.data(of: record) else { continue }
        local[id] = ChapterImage(id: record.sha256.hex, data: data, caption: record.caption)
      }
      var scenes = [ChapterImage]()
      for record in images where record.role.known == .scene && record.chapter == info.id {
        guard let data = try? await content.data(of: record) else { continue }
        scenes.append(ChapterImage(id: record.sha256.hex, data: data, caption: record.caption))
      }
      return .success(ChapterSource(chapter: info.id, number: info.number, title: info.title, sha256: info.sha256, document: document, images: local, scenes: scenes))
    } catch {
      return .failure(error)
    }
  }

  func retry(_ chapter: ChapterID) async {
    loads[chapter] = nil
    _ = await self.chapter(chapter)
    retries += 1
  }

  func versions(of chapters: [ChapterID]) -> [String] {
    chapters.map { chapter in "\(chapter.text)@\(book?.info(chapter)?.sha256.hex ?? "")" }
  }

  func render(_ chapter: ChapterID, style: ChapterStyle) async -> RenderedChapter? {
    guard let source = await self.chapter(chapter)?.source, !Task.isCancelled else { return nil }
    return await renders.rendered(source, style: style)
  }

  func relocated(_ anchor: ReadingAnchor) async -> ReadingAnchor {
    guard let source = await chapter(anchor.chapter)?.source else { return anchor }
    return anchor.relocate(in: source.document).anchor
  }

  func go(to anchor: ReadingAnchor, highlighting query: String? = nil, intent: PlaceIntent = .opened) async {
    navigationGeneration += 1
    let generation = navigationGeneration
    let target = await relocated(anchor)
    guard generation == navigationGeneration else { return }
    self.intent = intent
    dwell?.cancel()
    show(target)
    if let query { highlight = ReaderHighlight(chapter: target.chapter, paragraphIndex: target.paragraphIndex, query: query) }
  }

  private func relocate(to anchor: ReadingAnchor) async {
    navigationGeneration += 1
    let generation = navigationGeneration
    let target = await relocated(anchor)
    guard generation == navigationGeneration else { return }
    show(target)
  }

  func modeChanged() {
    guard let position else { return }
    navigationGeneration += 1
    show(position)
  }

  private func show(_ anchor: ReadingAnchor) {
    position = anchor
    reachedChapterEnd = false
    navigation = ReaderNavigation(anchor: anchor)
    guard let book else { return }
    if appearance.mode == .scroll, let window, window.order == book.order, window.chapters.contains(anchor.chapter) { return }
    window = ContinuousWindow(order: book.order, around: anchor.chapter)
  }

  func extend(forward: Bool) async {
    guard appearance.mode == .scroll, !isExtending, let start = window else { return }
    var next = start
    guard forward ? next.extendForward() : next.extendBackward() else { return }
    isExtending = true
    defer { isExtending = false }
    guard let reading = position?.chapter, next.chapters.contains(reading) else { return }
    if let chapter = forward ? next.chapters.last : next.chapters.first { _ = await self.chapter(chapter) }
    guard window == start, let reading = position?.chapter, next.chapters.contains(reading) else { return }
    window = next
  }

  func goToChapter(_ chapter: ChapterID, atEnd: Bool = false, intent: PlaceIntent = .opened) async {
    await go(to: ReadingAnchor(chapter: chapter, fraction: atEnd ? .end : .start, paragraphIndex: 0, paragraphHash: nil), intent: intent)
  }

  func goToNextChapter(intent: PlaceIntent) async {
    guard let next = nextChapter else { return }
    await goToChapter(next.id, intent: intent)
  }

  func goToPreviousChapter(atEnd: Bool = false, intent: PlaceIntent) async {
    guard let previous = previousChapter else { return }
    await goToChapter(previous.id, atEnd: atEnd, intent: intent)
  }

  func scrub(to value: Double) async {
    guard let book, !book.chapters.isEmpty else { return }
    let place = book.scale.place(at: value)
    let anchor = ReadingAnchor(chapter: book.chapters[place.chapter].id, fraction: ReadingFraction(clamping: place.fraction), paragraphIndex: 0, paragraphHash: nil)
    await go(to: anchor, intent: .chosen)
  }

  func paginated(_ rendered: RenderedChapter, pages: ChapterPages) -> Int? {
    guard let position, position.chapter == rendered.spans.chapter, !pages.ranges.isEmpty else { return nil }
    let index = pages.page(containing: offset(of: position, in: rendered))
    settlePage(index, of: rendered, pages: pages)
    return index
  }

  /// A search opens the page with the words found; a place read to the chapter's end opens its last page, wherever the last paragraph starts.
  private func offset(of place: ReadingAnchor, in rendered: RenderedChapter) -> Int {
    if intent == .opened, let highlight, highlight.chapter == place.chapter {
      let found = rendered.spans.matches(of: highlight.query, inParagraph: highlight.paragraphIndex, of: rendered.text.string).first
      return found?.location ?? rendered.spans.range(ofParagraph: highlight.paragraphIndex)?.location ?? rendered.spans.offset(for: place)
    }
    return place.fraction == .end ? rendered.text.length : rendered.spans.offset(for: place)
  }

  func turnPage(to slot: PageSlot, of rendered: RenderedChapter, pages: ChapterPages) async {
    userMoved()
    switch slot {
    case .page(let index): settlePage(index, of: rendered, pages: pages)
    case .next: await goToNextChapter(intent: .reading)
    case .previous: await goToPreviousChapter(atEnd: true, intent: .reading)
    }
  }

  private func settlePage(_ index: Int, of rendered: RenderedChapter, pages: ChapterPages) {
    guard pages.ranges.indices.contains(index) else { return }
    let isLast = index == pages.count - 1
    didSettle(at: rendered.spans.anchor(ofPage: pages.ranges[index], reachedEnd: isLast), reachedEnd: isLast)
  }

  func clearHighlight(_ shown: ReaderHighlight) {
    if highlight == shown { highlight = nil }
  }

  func didSettle(at anchor: ReadingAnchor, reachedEnd: Bool) {
    position = anchor
    reachedChapterEnd = reachedEnd
    if case .caughtUp = finish, let book, !context.policy.hasReachedEnd(of: anchor.position, chapterOrder: book.order) { finish = nil }
    evaluateConflict()
    trimLoads()
    switch intent {
    case .opened: return
    case .chosen: scheduleDwell()
    case .reading: keep(anchor)
    }
  }

  func userMoved() {
    guard intent != .reading else { return }
    intent = .reading
    if let position { keep(position) }
  }

  private func keep(_ anchor: ReadingAnchor) {
    record(anchor)
    scheduleDwell()
    evaluateFinish()
  }

  func userDidScroll() {
    userMoved()
    chrome.didScroll()
  }

  func flush() async {
    enqueue(intent == .reading ? position?.position : nil, flushing: true)
    await writes?.value
  }

  private func record(_ anchor: ReadingAnchor) {
    enqueue(anchor.position, flushing: false)
  }

  private func enqueue(_ position: ReadingPosition?, flushing: Bool) {
    guard isRecording else { return }
    let previous = writes
    let (sink, time) = (sink, context.clock().timeIntervalSince1970)
    writes = Task { [weak self] in
      await previous?.value
      do {
        if let position { try await sink.record(position, at: time) }
        if flushing { try await sink.flush() }
      } catch {
        self?.recordingFailed(error)
      }
    }
  }

  private func recordingFailed(_ error: any Error) {
    guard isRecording else { return }
    if let library = error as? LibraryError, case .notInLibrary = library { isRecording = false }
    guard !hasReportedRecordingFailure else { return }
    hasReportedRecordingFailure = true
    failure = ReaderErrors.presented(error)
  }

  private func scheduleDwell() {
    dwell?.cancel()
    let waits = [context.policy.dwellSeconds + 0.25, context.policy.dwellSeconds + ProgressDebounce.standard.minimumWriteInterval + 0.5]
    dwell = Task { [weak self] in
      var elapsed = 0.0
      for wait in waits {
        try? await Task.sleep(for: .seconds(wait - elapsed))
        elapsed = wait
        guard !Task.isCancelled, let self, self.intent != .opened, let position = self.position else { return }
        self.intent = .reading
        self.record(position)
        self.evaluateFinish()
      }
    }
  }

  private func evaluateFinish() {
    guard intent == .reading, !hasShownFinish, finish == nil, let position, let book, let item else { return }
    let prompt = FinishDecision.prompt(
      at: position, order: book.order, publication: item.work.publicationStatus?.known, status: item.status?.known, followed: item.work.followed,
      hasSource: item.work.source != nil, policy: context.policy)
    guard let prompt else { return }
    hasShownFinish = true
    finish = prompt
  }

  private func evaluateConflict() {
    guard conflict == nil, let book else { return }
    conflict = ConflictDecision.prompt(
      for: latestConflict, at: position, chapterNumbers: book.numbers, order: book.order, asks: context.preferences.asksAboutOtherDevices,
      quietThroughMillis: request.anchor == nil ? nil : openedAtMillis, answered: answered, policy: context.policy)
  }

  func answer(_ prompt: ConflictPrompt, jump: Bool) async {
    answered[prompt.key.device] = prompt.remote.position
    conflict = nil
    guard jump else { return }
    await go(to: prompt.remote)
  }

  func markFinished() async {
    finish = nil
    await perform { try await self.context.library.writes.setStatus(.finished, of: self.novel) }
  }

  func follow() async {
    finish = nil
    await perform { try await self.context.library.writes.follow(self.novel, true) }
  }

  func addBookmark(note: String?) async {
    guard let position else { return }
    let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
    await perform { try await self.context.library.writes.addBookmark(to: self.novel, at: position, note: trimmed?.isEmpty == false ? trimmed : nil) }
  }

  func removeBookmark(_ bookmark: BookmarkRecord) async {
    await perform { try await self.context.library.writes.removeBookmark(bookmark.id) }
  }

  func open(_ bookmark: BookmarkRecord) async {
    guard let source = await chapter(bookmark.chapter)?.source else { return }
    let share = Double(bookmark.paragraphIndex) / Double(max(source.document.paragraphs.count, 1))
    let anchor = ReadingAnchor(
      chapter: bookmark.chapter, fraction: ReadingFraction(clamping: share), paragraphIndex: bookmark.paragraphIndex, paragraphHash: bookmark.paragraphHash)
    await go(to: anchor)
  }

  func isAvailable(_ bookmark: BookmarkRecord) -> Bool {
    book?.info(bookmark.chapter) != nil
  }

  func zoom(_ attachment: FittedImageAttachment) {
    guard let image = attachment.picture else { return }
    zoomedImage = ZoomedImage(image: image, file: attachment.file, label: attachment.label)
  }

  func setMode(_ mode: ReadingMode) {
    guard appearance.mode != mode else { return }
    appearance.mode = mode
    commitAppearance()
  }

  func commitAppearance() {
    context.preferences.save(appearance, for: novel, scope: appearanceScope)
  }

  func revertAppearance(to saved: ReadingAppearance, scope: AppearanceScope) {
    appearance = saved
    appearanceScope = scope
  }

  func dismissTapZoneHint() {
    showsTapZoneHint = false
    context.preferences.hasShownTapZoneHint = true
  }

  private func detailChanged(_ detail: NovelDetail?) {
    evaluateFinish()
    guard let book, let revision = detail?.item.work.revision, revision != book.revision, revision != reloadedRevision else { return }
    reloadedRevision = revision
    Task { await reloadListing() }
  }

  private func reloadListing() async {
    guard let listing = try? await context.content.listing(of: novel), listing.book != nil, !listing.chapters.isEmpty else { return }
    let updated = ReaderBook(novel: novel, listing: listing)
    guard updated != book else { return }
    let changed = Set(updated.chapters.map(\.id)).filter { id in book?.info(id)?.sha256 != updated.info(id)?.sha256 }
    book = updated
    self.listing = listing
    for id in changed { loads[id] = nil }
    guard let position else { return }
    if updated.info(position.chapter) == nil {
      let fallback = Self.startAnchor(request: ReaderRequest(novel: novel), book: updated, progress: item?.progress, device: context.library.device.id)
      if let fallback { await go(to: fallback) }
    } else if changed.contains(position.chapter) || window?.order != updated.order {
      await relocate(to: position)
    }
  }

  private func trimLoads() {
    guard loads.count > Self.loadedChapterLimit, let book, let position, let current = book.index(of: position.chapter) else { return }
    let kept = Set(window?.chapters ?? [])
    let far = loads.keys.filter { id in !kept.contains(id) && (book.index(of: id).map { abs($0 - current) > Self.loadedChapterLimit / 2 } ?? true) }
    for id in far { loads[id] = nil }
  }

  private func perform(_ work: @escaping () async throws -> Void) async {
    do {
      try await work()
    } catch {
      failure = ReaderErrors.presented(error)
    }
  }
}
