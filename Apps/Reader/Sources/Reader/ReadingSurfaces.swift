import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SurfaceActions {
  let tapped: (CGPoint, CGSize) -> Void
  let link: (URL) -> Void
  let image: (FittedImageAttachment) -> Void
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
  let controller: ScrollSurfaceController
  let actions: SurfaceActions
  @State private var content = ScrollContent()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let chapters = model.window?.chapters ?? []
    ZStack(alignment: .bottom) {
      if content.chapters.isEmpty {
        placeholder
      } else {
        ScrollTextView(
          chapters: content.chapters, contentKey: content.key, navigation: model.navigation, highlight: highlight(in: content.chapters), palette: style.palette,
          margins: insets, reduceMotion: reduceMotion, controller: controller, events: events)
      }
      if !isContinuous, model.reachedChapterEnd, let next = model.nextChapter {
        Button {
          Task { await model.goToNextChapter(intent: .reading) }
        } label: {
          Text("Next: \(ReaderText.chapterName(next))", tableName: "Reader")
        }
        .buttonStyle(.shadowFilled)
        .padding(.bottom, Spacing.space8)
        .accessibilityIdentifier(ReaderAccessibilityID.nextChapterEnd)
      }
    }
    .task(id: ContentRequest(versions: model.versions(of: chapters), style: style, retries: model.retries)) { await build(chapters) }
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
      userMoved: { model.userDidScroll() }, tapped: actions.tapped, link: actions.link, image: actions.image, key: actions.key)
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

struct PageTurn: Equatable {
  let step: Int
  let id = UUID()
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
  @State private var slot: PageSlot?
  @State private var programmaticSlot: PageSlot?
  @State private var texts = PageTexts()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { geometry in
      let size = pageSize(in: geometry.size)
      let chapter = model.position?.chapter
      Group {
        if let content, content.key.chapter == chapter {
          strip(content, frame: geometry.size, size: size)
        } else if let chapter, case .failed(let error) = model.loads[chapter] {
          ChapterFailure(error: error) { Task { await model.retry(chapter) } }
        } else {
          ShadowLoading(Text("Opening the chapter", tableName: "Reader")).accessibilityIdentifier(ReaderAccessibilityID.pageLoading)
        }
      }
      .task(id: PaginationRequest(chapter: chapter, style: style, size: size, navigation: model.navigation?.id, retries: model.retries)) {
        await paginate(chapter, size: size)
      }
    }
  }

  private func pageSize(in frame: CGSize) -> CGSize {
    CGSize(width: max(1, frame.width - insets.width * 2), height: max(1, frame.height - insets.height * 2 - Self.footerHeight))
  }

  private func strip(_ content: PagedContent, frame: CGSize, size: CGSize) -> some View {
    ScrollView(.horizontal) {
      LazyHStack(spacing: 0) {
        if let previous = model.previousChapter { sentinel(previous, frame: frame).id(PageSlot.previous) }
        ForEach(content.pages.ranges.indices, id: \.self) { index in
          page(index, of: content, frame: frame, size: size).id(PageSlot.page(index))
        }
        if let next = model.nextChapter { sentinel(next, frame: frame).id(PageSlot.next) }
      }
      .scrollTargetLayout()
    }
    .scrollTargetBehavior(.paging)
    .scrollPosition(id: $slot)
    .scrollIndicators(.hidden)
    .environment(\.layoutDirection, style.isRightToLeft ? .rightToLeft : .leftToRight)
    .onChange(of: slot) { _, slot in arrive(at: slot, content: content) }
    .onChange(of: turn) { _, turn in if let turn { step(turn.step, pages: content.pages) } }
  }

  private func page(_ index: Int, of content: PagedContent, frame: CGSize, size: CGSize) -> some View {
    VStack(spacing: 0) {
      PageTextView(
        text: texts.text(index, of: content, highlight: model.highlight, color: style.palette.highlight), insets: insets, containerSize: size,
        events: PageEvents(tapped: actions.tapped, link: actions.link, image: actions.image, key: actions.key)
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
    .environment(\.layoutDirection, .leftToRight)
    .frame(width: frame.width, height: frame.height)
  }

  private func sentinel(_ chapter: ReaderChapterInfo, frame: CGSize) -> some View {
    VStack(spacing: Spacing.space3) {
      ProgressView()
      Text(verbatim: ReaderText.chapterName(chapter))
        .shadowFont(.headline)
        .foregroundStyle(style.palette.secondaryText.color)
    }
    .frame(width: frame.width, height: frame.height)
  }

  private func paginate(_ chapter: ChapterID?, size: CGSize) async {
    guard let chapter, let info = model.book?.info(chapter) else { return }
    let key = PageKey(chapter: chapter, sha256: info.sha256, style: style, size: size)
    if model.pagination.cached(key) == nil {
      try? await Task.sleep(for: Self.resizeDelay)
      guard !Task.isCancelled else { return }
    }
    guard let rendered = await model.render(chapter, style: style), let pages = await model.pagination.pages(for: rendered, key: key) else { return }
    guard !Task.isCancelled, let index = model.paginated(rendered, pages: pages) else { return }
    content = PagedContent(rendered: rendered, pages: pages, key: key)
    let target = PageSlot.page(index)
    if slot != target {
      programmaticSlot = target
      slot = target
    }
  }

  private func arrive(at slot: PageSlot?, content: PagedContent) {
    guard let slot else { return }
    guard slot != programmaticSlot else {
      programmaticSlot = nil
      return
    }
    programmaticSlot = nil
    if case .page(let index) = slot {
      AccessibilityNotification.Announcement(String(localized: "Page \(index + 1) of \(content.pages.count)", table: "Reader")).post()
    }
    Task { await model.turnPage(to: slot, of: content.rendered, pages: content.pages) }
  }

  private func step(_ turn: Int, pages: ChapterPages) {
    guard turn != 0 else { return }
    let target: PageSlot? =
      switch slot {
      case .page(let index) where index + turn >= pages.count: model.nextChapter == nil ? nil : .next
      case .page(let index) where index + turn < 0: model.previousChapter == nil ? nil : .previous
      case .page(let index): .page(index + turn)
      default: nil
      }
    guard let target else { return }
    withAnimation(reduceMotion ? nil : .smooth) { slot = target }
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
