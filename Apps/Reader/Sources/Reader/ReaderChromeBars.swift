import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct ChromeButton: View {
  let title: Text
  let systemImage: String
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(title)
    .accessibilityIdentifier(identifier)
  }
}

struct ReaderTopBar: View {
  let model: ReaderModel
  let close: () -> Void
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    ShadowGlassGroup(spacing: Spacing.space2) {
      if sizeClass == .compact {
        VStack(spacing: Spacing.space2) {
          HStack(spacing: Spacing.space2) {
            closeButton
            Spacer(minLength: Spacing.space2)
            actions
          }
          title
        }
      } else {
        HStack(spacing: Spacing.space2) {
          closeButton
          Spacer(minLength: Spacing.space2)
          title
          Spacer(minLength: Spacing.space2)
          actions
        }
      }
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.top, Spacing.space2)
  }

  private var closeButton: some View {
    ShadowIconButtonGroup {
      ChromeButton(title: Text("Close", tableName: "Reader"), systemImage: "chevron.backward", identifier: ReaderAccessibilityID.close, action: close)
    }
  }

  private var title: some View {
    VStack(spacing: 0) {
      Text(verbatim: model.book?.title ?? "")
        .shadowFont(.headline)
        .lineLimit(1)
      if let chapter = model.currentChapter {
        Text(verbatim: ReaderText.chapterName(chapter))
          .shadowFont(.caption)
          .lineLimit(1)
      }
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space1)
    .shadowGlass()
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
    .accessibilityIdentifier(ReaderAccessibilityID.title)
  }

  private var actions: some View {
    ShadowIconButtonGroup {
      ChromeButton(title: Text("Contents", tableName: "Reader"), systemImage: "list.bullet", identifier: ReaderAccessibilityID.contents) {
        model.chrome.present(.contents)
      }
      ChromeButton(title: Text("Bookmarks", tableName: "Reader"), systemImage: "bookmark", identifier: ReaderAccessibilityID.bookmarks) {
        model.chrome.present(.bookmarks)
      }
      if model.wikiPlace != nil {
        ChromeButton(title: Text("Wiki", tableName: "Reader"), systemImage: "character.book.closed", identifier: ReaderAccessibilityID.wiki) {
          model.chrome.present(.wiki)
        }
      }
      ModeMenu(model: model)
      ChromeButton(title: Text("Appearance", tableName: "Reader"), systemImage: "textformat.size", identifier: ReaderAccessibilityID.appearance) {
        model.chrome.present(.appearance)
      }
    }
  }
}

struct ModeMenu: View {
  let model: ReaderModel

  var body: some View {
    Menu {
      ForEach(ReadingMode.allCases) { mode in
        ShadowMenuChoice(isSelected: model.appearance.mode == mode, identifier: ReaderAccessibilityID.modeOption(mode.rawValue)) {
          model.setMode(mode)
        } title: {
          ReaderText.mode(mode)
        }
      }
    } label: {
      Label {
        Text("Mode", tableName: "Reader")
      } icon: {
        Image(systemName: symbol)
      }
      .labelStyle(.iconOnly)
      .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
      .contentShape(Rectangle())
    }
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .accessibilityValue(ReaderText.mode(model.appearance.mode))
    .accessibilityIdentifier(ReaderAccessibilityID.mode)
  }

  private var symbol: String {
    switch model.appearance.mode {
    case .scroll: "scroll"
    case .paged: "book.pages"
    case .chapter: "doc.plaintext"
    }
  }
}

struct ReaderBottomBar: View {
  let model: ReaderModel
  @State private var scrub: Double?
  @State private var isDragging = false

  var body: some View {
    VStack(spacing: Spacing.space2) {
      Text(verbatim: label)
        .shadowFont(.caption)
        .monospacedDigit()
        .accessibilityIdentifier(ReaderAccessibilityID.place)
      HStack(spacing: Spacing.space2) {
        ChromeButton(title: Text("Go to Previous Chapter", tableName: "Reader"), systemImage: "backward.end", identifier: ReaderAccessibilityID.previousChapter) {
          Task { await model.goToPreviousChapter(intent: .chosen) }
        }
        .disabled(model.previousChapter == nil)
        slider
        ChromeButton(title: Text("Go to Next Chapter", tableName: "Reader"), systemImage: "forward.end", identifier: ReaderAccessibilityID.nextChapter) {
          Task { await model.goToNextChapter(intent: .chosen) }
        }
        .disabled(model.nextChapter == nil)
      }
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space3)
    .shadowGlass(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
    .frame(maxWidth: ShadowMetrics.readableWidth)
    .padding(.horizontal, Spacing.space4)
    .padding(.bottom, Spacing.space3)
  }

  private var slider: some View {
    Slider(value: Binding(get: { scrub ?? model.bookProgress }, set: set), in: 0...1) { editing in
      isDragging = editing
      guard !editing, let value = scrub else { return }
      commit(value)
    } label: {
      Text("Place in the novel", tableName: "Reader")
    }
    .background(alignment: .bottom) { ticks }
    .accessibilityValue(Text(verbatim: label))
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: Task { await model.goToNextChapter(intent: .chosen) }
      case .decrement: Task { await model.goToPreviousChapter(intent: .chosen) }
      @unknown default: break
      }
    }
    .accessibilityIdentifier(ReaderAccessibilityID.scrubber)
  }

  @ViewBuilder
  private var ticks: some View {
    if let ticks = model.book?.scale.ticks, !ticks.isEmpty {
      GeometryReader { geometry in
        ForEach(ticks, id: \.self) { tick in
          Capsule()
            .fill(ShadowColor.textTertiary)
            .frame(width: 1, height: Spacing.space1)
            .position(x: geometry.size.width * tick, y: geometry.size.height)
        }
      }
      .frame(height: Spacing.space1)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }

  private func set(_ value: Double) {
    scrub = value
    if !isDragging { commit(value) }
  }

  private func commit(_ value: Double) {
    scrub = nil
    Task { await model.scrub(to: value) }
  }

  private var label: String {
    guard let book = model.book, !book.chapters.isEmpty else { return "" }
    if let scrub {
      let place = book.scale.place(at: scrub)
      return ReaderText.place(book.chapters[place.chapter], fraction: place.fraction)
    }
    guard let chapter = model.currentChapter, let position = model.position else { return "" }
    return ReaderText.place(chapter, fraction: position.fraction.value)
  }
}

struct TapZoneHint: View {
  let layout: TapZoneLayout
  let isRightToLeft: Bool
  let isVertical: Bool
  let palette: ReaderPalette
  let dismiss: () -> Void

  var body: some View {
    zones
      .padding(Spacing.space2)
      .background(palette.surface.color.opacity(0.94))
      .contentShape(Rectangle())
      .onTapGesture(perform: dismiss)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(instructions)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction(named: Text("Dismiss", tableName: "Reader"), dismiss)
      .accessibilityIdentifier(ReaderAccessibilityID.tapZoneHint)
  }

  @ViewBuilder
  private var zones: some View {
    if isVertical {
      VStack(spacing: Spacing.space1) {
        zone(atStart: true)
        zone(text: Text("Show controls", tableName: "Reader"))
        zone(atStart: false)
      }
    } else {
      HStack(spacing: Spacing.space1) {
        zone(atStart: true)
        zone(text: Text("Show controls", tableName: "Reader"))
        zone(atStart: false)
      }
    }
  }

  private var instructions: Text {
    #if os(macOS)
      isVertical
        ? Text("Click the top or bottom to move a screen and the middle to show the controls", tableName: "Reader")
        : Text("Click the sides to turn pages and the middle to show the controls", tableName: "Reader")
    #else
      isVertical
        ? Text("Tap the top or bottom to move a screen and the middle to show the controls", tableName: "Reader")
        : Text("Tap the sides to turn pages and the middle to show the controls", tableName: "Reader")
    #endif
  }

  private func zone(atStart: Bool) -> some View {
    let size = CGSize(width: 3, height: 3)
    let point = CGPoint(x: atStart ? 0 : 3, y: atStart ? 0 : 3)
    let isForward = TapZones.action(at: point, in: size, layout: layout, isRightToLeft: isRightToLeft, isVertical: isVertical) == .forward
    let text =
      switch (isVertical, isForward) {
      case (true, true): Text("Forward one screen", tableName: "Reader")
      case (true, false): Text("Back one screen", tableName: "Reader")
      case (false, true): Text("Forward one page", tableName: "Reader")
      case (false, false): Text("Back one page", tableName: "Reader")
      }
    return zone(text: text)
  }

  private func zone(text: Text) -> some View {
    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
      .fill(palette.rule.color.opacity(0.35))
      .background(palette.surface.color.opacity(0.94), in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
      .overlay {
        text
          .shadowFont(.callout)
          .multilineTextAlignment(.center)
          .foregroundStyle(palette.secondaryText.color)
          .padding(Spacing.space2)
      }
  }
}
