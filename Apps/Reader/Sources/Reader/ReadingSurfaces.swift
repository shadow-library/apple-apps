import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SurfaceActions {
  let tapped: (CGPoint, CGSize) -> Void
  let link: (URL) -> Void
  let image: (FittedImageAttachment) -> Void
  let footnote: (FootnoteReference) -> Void
  let key: (ReaderKeyCommand) -> Void
}

private struct ContentRequest: Hashable {
  let versions: [String]
  let style: ChapterStyle
  let retries: Int
}

struct ScrollReadingSurface: View {
  let model: ReaderModel
  let style: ChapterStyle
  let isContinuous: Bool
  let insets: CGSize
  let clearance: CGFloat
  let controller: ScrollSurfaceController
  let actions: SurfaceActions
  @State private var content = ScrollContent()
  @State private var pullState = ChapterPullState()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let chapters = model.window?.chapters ?? []
    ZStack(alignment: .bottom) {
      if content.chapters.isEmpty {
        placeholder.showsControlsOnTap(actions)
      } else {
        ScrollTextView(
          chapters: content.chapters, contentKey: content.key, navigation: model.navigation, highlight: highlight(in: content.chapters), palette: style.palette,
          margins: insets, clearance: clearance, reduceMotion: reduceMotion, controller: controller, events: events)
      }
      if !isContinuous {
        ChapterPullHint(
          state: pullState, previous: model.previousChapter, next: model.nextChapter, palette: style.palette, insets: insets, clearance: clearance)
      }
      if !isContinuous, model.reachedChapterEnd, let next = model.nextChapter {
        Button {
          Task { await model.goToNextChapter(intent: .reading) }
        } label: {
          Text("Next: \(ReaderText.chapterName(next))", tableName: "Reader")
        }
        .buttonStyle(.shadowFilled)
        .padding(.bottom, Spacing.space8)
        .hidden(during: pullState)
        .accessibilityIdentifier(ReaderAccessibilityID.nextChapterEnd)
      }
    }
    .task(id: ContentRequest(versions: model.versions(of: chapters), style: style, retries: model.retries)) { await build(chapters) }
    .fadesHighlight(of: model, shownIn: content.chapters.map(\.spans.chapter))
  }

  @ViewBuilder
  private var placeholder: some View {
    if let chapter = model.position?.chapter, case .failed(let error) = model.loads[chapter] {
      ChapterFailure(error: error) { Task { await model.retry(chapter) } }
    } else {
      ShadowLoading(Text("Opening the chapter", tableName: "Reader")).accessibilityIdentifier(ReaderAccessibilityID.pageLoading)
    }
  }

  private var events: ScrollEvents {
    ScrollEvents(
      settled: { anchor, reachedEnd in model.didSettle(at: anchor, reachedEnd: reachedEnd) },
      nearEdge: { edge in if isContinuous { Task { await model.extend(forward: edge == .bottom) } } },
      userMoved: { model.userDidScroll() }, pullEdges: pullEdges, pulled: { if pullState.pull != $0 { pullState.pull = $0 } }, pullReleased: turnChapter, tapped: actions.tapped,
      link: actions.link, image: actions.image, footnote: actions.footnote, key: actions.key)
  }

  private var pullEdges: Set<VerticalEdge> {
    guard !isContinuous else { return [] }
    var edges = Set<VerticalEdge>()
    if model.previousChapter != nil { edges.insert(.top) }
    if model.nextChapter != nil { edges.insert(.bottom) }
    return edges
  }

  private func turnChapter(past edge: VerticalEdge) {
    Task {
      switch edge {
      case .top: await model.goToPreviousChapter(atEnd: true, intent: .reading)
      case .bottom: await model.goToNextChapter(intent: .reading)
      }
    }
  }

  private func highlight(in rendered: [RenderedChapter]) -> ScrollHighlight? {
    guard let highlight = model.highlight, let chapter = rendered.first(where: { $0.spans.chapter == highlight.chapter }) else { return nil }
    let ranges = chapter.spans.matches(of: highlight.query, inParagraph: highlight.paragraphIndex, of: chapter.text.string)
    return ScrollHighlight(chapter: highlight.chapter, ranges: ranges, id: highlight.id)
  }

  private func build(_ chapters: [ChapterID]) async {
    var built = [RenderedChapter]()
    for chapter in chapters {
      let rendered = await model.render(chapter, style: style)
      guard !Task.isCancelled else { return }
      if let rendered { built.append(rendered) }
    }
    content = ScrollContent(chapters: built, key: [style.renderKey] + model.versions(of: built.map(\.spans.chapter)))
  }
}

private struct ScrollContent {
  var chapters: [RenderedChapter] = []
  var key: [String] = []
}

nonisolated enum PageSlot: Hashable, Sendable {
  case previous
  case page(Int)
  case next
}

private struct PagedContent {
  let rendered: RenderedChapter
  let pages: ChapterPages
  let key: PageKey
}

/// Where the strip opens. A new id builds a new strip, so a page is always asked for before the strip's first layout.
private struct PagePlacement: Equatable {
  let id = UUID()
  var index: Int
}

/// Each page's text is cut once per chapter layout and search highlight, so a page view is handed the same text on every update.
@MainActor
private final class PageTexts {
  private var built: NSAttributedString?
  private var key: PageKey?
  private var highlight: UUID?
  private var source: NSAttributedString?
  private var texts: [Int: NSAttributedString] = [:]

  func text(_ index: Int, of content: PagedContent, highlight: ReaderHighlight?, color: ShadowRGBA) -> NSAttributedString {
    let shown = highlight?.chapter == content.key.chapter ? highlight : nil
    if built !== content.rendered.text || key != content.key || self.highlight != shown?.id {
      built = content.rendered.text
      key = content.key
      self.highlight = shown?.id
      source = Self.highlighted(content.rendered, highlight: shown, color: color)
      texts = [:]
    }
    if let text = texts[index] { return text }
    let text = ChapterPaginator.pageText(content.pages.ranges[index], of: source ?? content.rendered.text)
    texts[index] = text
    return text
  }

  private static func highlighted(_ rendered: RenderedChapter, highlight: ReaderHighlight?, color: ShadowRGBA) -> NSAttributedString {
    guard let highlight else { return rendered.text }
    let ranges = rendered.spans.matches(of: highlight.query, inParagraph: highlight.paragraphIndex, of: rendered.text.string)
    guard !ranges.isEmpty else { return rendered.text }
    let text = NSMutableAttributedString(attributedString: rendered.text)
    for range in ranges { text.addAttribute(.backgroundColor, value: PlatformColor(color), range: range) }
    return text
  }
}

struct PagedReadingSurface: View {
  static let footerHeight: CGFloat = 28
  static let resizeDelay = Duration.milliseconds(150)

  let model: ReaderModel
  let style: ChapterStyle
  let insets: CGSize
  let actions: SurfaceActions
  let turn: PageTurn?
  @State private var content: PagedContent?
  @State private var placement = PagePlacement(index: 0)
  @State private var texts = PageTexts()

  var body: some View {
    GeometryReader { geometry in
      let size = pageSize(in: geometry.size)
      let chapter = model.position?.chapter
      Group {
        if let content, content.key.chapter == chapter {
          strip(content, frame: geometry.size, size: size)
        } else if let chapter, case .failed(let error) = model.loads[chapter] {
          ChapterFailure(error: error) { Task { await model.retry(chapter) } }.showsControlsOnTap(actions)
        } else {
          ShadowLoading(Text("Opening the chapter", tableName: "Reader")).accessibilityIdentifier(ReaderAccessibilityID.pageLoading).showsControlsOnTap(actions)
        }
      }
      .fadesHighlight(of: model, shownIn: content.map { [$0.key.chapter] } ?? [])
      .task(id: PaginationRequest(chapter: chapter, style: style, size: size, navigation: model.navigation?.id, retries: model.retries)) {
        await paginate(chapter, size: size)
      }
    }
  }

  private func pageSize(in frame: CGSize) -> CGSize {
    CGSize(width: max(1, frame.width - insets.width * 2), height: max(1, frame.height - insets.height * 2 - Self.footerHeight))
  }

  private func strip(_ content: PagedContent, frame: CGSize, size: CGSize) -> some View {
    let slots = slots(of: content.pages)
    let first = model.previousChapter == nil ? 0 : 1
    return PageStrip(
      count: slots.count, pages: first..<(first + content.pages.count), start: first + placement.index, frame: frame, isReversed: style.isRightToLeft, turn: turn,
      arrived: { arrive(at: slots[$0], content: content) }
    ) { index in
      switch slots[index] {
      case .previous: if let previous = model.previousChapter { sentinel(previous) }
      case .page(let page): self.page(page, of: content, frame: frame, size: size)
      case .next: if let next = model.nextChapter { sentinel(next) }
      }
    }
    .id(StripIdentity(placement: placement.id, frame: frame, slots: slots.count))
  }

  private func slots(of pages: ChapterPages) -> [PageSlot] {
    var slots = pages.ranges.indices.map(PageSlot.page)
    if model.previousChapter != nil { slots.insert(.previous, at: 0) }
    if model.nextChapter != nil { slots.append(.next) }
    return slots
  }

  private func page(_ index: Int, of content: PagedContent, frame: CGSize, size: CGSize) -> some View {
    VStack(spacing: 0) {
      PageTextView(
        text: texts.text(index, of: content, highlight: model.highlight, color: style.palette.highlight), insets: insets, containerSize: size,
        events: PageEvents(tapped: actions.tapped, link: actions.link, image: actions.image, footnote: actions.footnote, key: actions.key)
      )
      .accessibilityIdentifier(ReaderAccessibilityID.page(index))
      Text("Page \(index + 1) of \(content.pages.count)", tableName: "Reader")
        .shadowFont(.caption)
        .foregroundStyle(style.palette.tertiaryText.color)
        .monospacedDigit()
        .frame(height: Self.footerHeight)
        .padding(.bottom, insets.height)
        .accessibilityIdentifier(ReaderAccessibilityID.pageNumber(index))
    }
    .frame(width: frame.width, height: frame.height)
  }

  private func sentinel(_ chapter: ReaderChapterInfo) -> some View {
    VStack(spacing: Spacing.space3) {
      ProgressView()
      Text(verbatim: ReaderText.chapterName(chapter))
        .shadowFont(.headline)
        .foregroundStyle(style.palette.secondaryText.color)
    }
    .showsControlsOnTap(actions)
  }

  private func paginate(_ chapter: ChapterID?, size: CGSize) async {
    guard let chapter, let info = model.book?.info(chapter) else { return }
    let key = PageKey(chapter: chapter, sha256: info.sha256, style: style, size: size)
    if content?.key.chapter == chapter, model.pagination.cached(key) == nil {
      try? await Task.sleep(for: Self.resizeDelay)
      guard !Task.isCancelled else { return }
    }
    guard let rendered = await model.render(chapter, style: style), let pages = await model.pagination.pages(for: rendered, key: key) else { return }
    guard !Task.isCancelled, let index = model.paginated(rendered, pages: pages) else { return }
    let showsSamePage = content?.key == key && placement.index == index
    content = PagedContent(rendered: rendered, pages: pages, key: key)
    if !showsSamePage { placement = PagePlacement(index: index) }
  }

  private func arrive(at slot: PageSlot, content: PagedContent) {
    if case .page(let index) = slot {
      placement.index = index
      AccessibilityNotification.Announcement(String(localized: "Page \(index + 1) of \(content.pages.count)", table: "Reader")).post()
    }
    Task { await model.turnPage(to: slot, of: content.rendered, pages: content.pages) }
  }
}

private struct StripIdentity: Hashable {
  let placement: UUID
  let width: CGFloat
  let height: CGFloat
  let slots: Int

  init(placement: UUID, frame: CGSize, slots: Int) {
    self.placement = placement
    width = frame.width
    height = frame.height
    self.slots = slots
  }
}

private struct PaginationRequest: Hashable {
  let chapter: ChapterID?
  let style: ChapterStyle
  let size: CGSize
  let navigation: UUID?
  let retries: Int

  func hash(into hasher: inout Hasher) {
    hasher.combine(chapter)
    hasher.combine(style)
    hasher.combine(size.width)
    hasher.combine(size.height)
    hasher.combine(navigation)
    hasher.combine(retries)
  }
}

struct ChapterFailure: View {
  let error: PresentedError
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(Text("This chapter couldn’t be opened", tableName: "Reader"), kind: .error, message: error.text, identifier: ReaderAccessibilityID.chapterFailed) {
      Button(action: retry) {
        Text("Try Again", tableName: "Reader")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(ReaderAccessibilityID.chapterRetry)
    }
  }
}

private struct HiddenDuringPull: ViewModifier {
  let state: ChapterPullState

  func body(content: Content) -> some View {
    content.opacity(state.pull == nil ? 1 : 0)
  }
}

private struct HighlightFade: ViewModifier {
  let model: ReaderModel
  let shown: ReaderHighlight?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content.task(id: shown?.id) {
      guard let shown else { return }
      try? await Task.sleep(for: .seconds(reduceMotion ? ReaderModel.reducedMotionHighlightSeconds : ReaderModel.highlightSeconds))
      guard !Task.isCancelled else { return }
      model.clearHighlight(shown)
    }
  }
}

extension View {
  fileprivate func hidden(during state: ChapterPullState) -> some View {
    modifier(HiddenDuringPull(state: state))
  }

  /// The mark starts to fade only once its chapter is on screen.
  fileprivate func fadesHighlight(of model: ReaderModel, shownIn chapters: [ChapterID]) -> some View {
    modifier(HighlightFade(model: model, shown: model.highlight.flatMap { chapters.contains($0.chapter) ? $0 : nil }))
  }

  /// A page without text still shows the controls when it is tapped, so the reader can always leave it.
  fileprivate func showsControlsOnTap(_ actions: SurfaceActions) -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
      .onTapGesture { actions.tapped(CGPoint(x: 0.5, y: 0.5), CGSize(width: 1, height: 1)) }
  }
}
