import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ReaderScreen: View {
  @State private var model: ReaderModel
  @State private var controller = ScrollSurfaceController()
  @State private var turn: PageTurn?
  @State private var reservedInset: CGFloat = 0
  @State private var topBarHeight: CGFloat = 0
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17
  @FocusState private var isFocused: Bool
  private let appScheme: ColorScheme
  private let onClose: (() -> Void)?

  /// `appScheme` comes from outside the reader, whose own scheme is the page's: read here, Automatic would follow the theme it replaces.
  init(request: ReaderRequest, context: ReaderContext, appScheme: ColorScheme, onClose: (() -> Void)? = nil) {
    _model = State(initialValue: ReaderModel(request: request, context: context))
    self.appScheme = appScheme
    self.onClose = onClose
  }

  var body: some View {
    let palette = palette(for: model.appearance.theme)
    content(palette: palette)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { palette.surface.color.ignoresSafeArea() }
      .preferredColorScheme(palette.colorScheme)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(ReaderAccessibilityID.screen)
      .focusedSceneValue(\.readerModel, model)
      .task { await model.load() }
      .task { await model.observeDetail() }
      .task { await model.observeConflicts() }
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { ReaderBackgroundWork.run { await model.flush() } }
      }
      .onChange(of: model.appearance.mode) { _, _ in model.modeChanged() }
      .onDisappear { Task { await model.flush() } }
      .onAppear {
        model.chrome.isPinned = voiceOver
        isFocused = true
      }
      .onChange(of: voiceOver) { _, isOn in model.chrome.isPinned = isOn }
      .sheet(item: $model.chrome.sheet) { sheet in
        sheetContent(sheet).preferredColorScheme(palette.colorScheme)
      }
      .sheet(item: $model.footnote) { footnote in
        FootnoteSheet(footnote: footnote).preferredColorScheme(palette.colorScheme)
      }
      .zoomsImage($model.zoomedImage)
      .shadowAlert(
        conflictTitle, isPresented: conflictShown, presenting: model.conflict
      ) { prompt in
        Button {
          Task { await model.answer(prompt, jump: true) }
        } label: {
          Text("Jump to Chapter \(prompt.remoteChapterNumber)", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.conflictJump)
        Button(role: .cancel) {
          Task { await model.answer(prompt, jump: false) }
        } label: {
          Text("Stay at Chapter \(prompt.localChapterNumber)", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.conflictStay)
      } message: { prompt in
        Text("\(prompt.deviceName) is at Chapter \(prompt.remoteChapterNumber). This device is at Chapter \(prompt.localChapterNumber).", tableName: "Reader")
      }
      .shadowAlert(
        Text("Open this link?", tableName: "Reader"), isPresented: Binding(get: { model.pendingLink != nil }, set: { if !$0 { model.pendingLink = nil } }),
        presenting: model.pendingLink
      ) { url in
        Button {
          openURL(url)
        } label: {
          Text("Open Link", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.linkOpen)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.linkCancel)
      } message: { url in
        Text("This leaves Shadow Reader for \(url.absoluteString).", tableName: "Reader")
      }
      .shadowAlert(
        Text("You reached the end", tableName: "Reader"),
        isPresented: Binding(get: { model.finish == .finished }, set: { if !$0, model.finish == .finished { model.finish = nil } }),
        presenting: model.finish
      ) { _ in
        Button {
          Task { await model.markFinished() }
        } label: {
          Text("Mark as Finished", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.finishMark)
        Button(role: .cancel) {
          model.finish = nil
        } label: {
          Text("Not Now", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.finishNotNow)
      } message: { _ in
        Text("The novel is complete. Mark it as finished in your library?", tableName: "Reader")
      }
      .shadowAlert(
        Text(verbatim: model.failure?.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }), presenting: model.failure
      ) { _ in
        Button {
          model.failure = nil
        } label: {
          Text("OK", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.alertOK)
      } message: { presented in
        if let detail = presented.detail { Text(verbatim: detail) }
      }
      #if os(iOS)
        .statusBarHidden(!model.chrome.showsControls)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
      #else
        .frame(minWidth: 480, minHeight: 420)
      #endif
      .persistentSystemOverlays(model.chrome.showsControls ? .automatic : .hidden)
      .navigationBarBackButtonHidden(true)
      .focusable()
      .focusEffectDisabled()
      .focused($isFocused)
      .onKeyPress(phases: .down) { press in
        guard let command = ReaderKeyPresses.command(key: press.key, modifiers: press.modifiers) else { return .ignored }
        perform(command)
        return .handled
      }
  }

  @ViewBuilder
  private func content(palette: ReaderPalette) -> some View {
    switch model.phase {
    case .loading:
      ShadowLoading(Text("Opening the novel", tableName: "Reader")).accessibilityIdentifier(ReaderAccessibilityID.loading)
    case .failed(let error):
      unavailable(Text("This novel couldn’t be opened", tableName: "Reader"), kind: .error, message: error.text, identifier: ReaderAccessibilityID.failed, retry: true)
    case .notOnDevice:
      unavailable(
        Text("Not on this device", tableName: "Reader"), kind: .empty, message: Text("Download the novel from its page in your library to read it here.", tableName: "Reader"),
        identifier: ReaderAccessibilityID.notOnDevice, retry: false)
    case .empty:
      unavailable(
        Text("No chapters", tableName: "Reader"), kind: .empty, message: Text("This novel has no chapters on this device.", tableName: "Reader"),
        identifier: ReaderAccessibilityID.empty, retry: false)
    case .ready:
      reading(palette: palette)
    }
  }

  private func unavailable(_ title: Text, kind: ShadowContentUnavailableKind, message: Text, identifier: String, retry: Bool) -> some View {
    ShadowContentUnavailable(title, kind: kind, message: message, identifier: identifier) {
      HStack(spacing: Spacing.space3) {
        if retry {
          Button {
            Task { await model.load() }
          } label: {
            Text("Try Again", tableName: "Reader")
          }
          .buttonStyle(.shadowFilled)
          .accessibilityIdentifier(ReaderAccessibilityID.retry)
        }
        Button(action: close) {
          Text("Close", tableName: "Reader")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(ReaderAccessibilityID.closeUnavailable)
      }
    }
  }

  private func reading(palette: ReaderPalette) -> some View {
    GeometryReader { geometry in
      let style = style(palette: palette)
      let insets = insets(for: geometry)
      ZStack {
        surface(style: style, insets: insets, clearance: clearance(in: geometry, insets: insets))
          .ignoresSafeArea()
        if model.appearance.dimming > 0 {
          ReaderPalette.dimming.color.opacity(model.appearance.dimming)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        if showsTapZoneHint, !voiceOver {
          TapZoneHint(layout: model.appearance.tapZones, isRightToLeft: isPagedRightToLeft, palette: palette) {
            model.dismissTapZoneHint()
          }
        }
        chrome(palette: palette)
      }
      .onAppear { reserve(geometry) }
      .onChange(of: max(geometry.safeAreaInsets.top, geometry.safeAreaInsets.bottom)) { _, _ in reserve(geometry) }
      .onChange(of: geometry.size.width) { _, _ in
        reservedInset = 0
        reserve(geometry)
      }
    }
  }

  @ViewBuilder
  private func surface(style: ChapterStyle, insets: CGSize, clearance: CGFloat) -> some View {
    let actions = SurfaceActions(
      tapped: { point, size in tapped(at: point, in: size) },
      link: { url in if ReaderLinks.isAllowed(url) { model.pendingLink = url } },
      image: { model.zoom($0) },
      footnote: { model.footnote = $0 },
      key: { perform($0) })
    switch model.appearance.mode {
    case .scroll:
      ScrollReadingSurface(model: model, style: style, isContinuous: true, insets: insets, clearance: clearance, controller: controller, actions: actions)
    case .chapter:
      ScrollReadingSurface(model: model, style: style, isContinuous: false, insets: insets, clearance: clearance, controller: controller, actions: actions)
    case .paged:
      PagedReadingSurface(model: model, style: style, insets: insets, actions: actions, turn: turn)
    }
  }

  private func chrome(palette: ReaderPalette) -> some View {
    VStack(spacing: 0) {
      if model.chrome.showsControls {
        ReaderTopBar(model: model, close: close)
          .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { topBarHeight = $0 })
          .background(alignment: .top) { scrim(palette: palette) }
          .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
      }
      Spacer(minLength: 0)
      if case .caughtUp(let canFollow) = model.finish { caughtUp(canFollow: canFollow) }
      if model.chrome.showsControls {
        ReaderBottomBar(model: model)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: model.chrome.showsControls)
  }

  private func scrim(palette: ReaderPalette) -> some View {
    VStack(spacing: 0) {
      palette.surface.color
      LinearGradient(colors: [palette.surface.color, palette.surface.color.opacity(0)], startPoint: .top, endPoint: .bottom)
        .frame(height: Spacing.space6)
    }
    .padding(.bottom, -Spacing.space6)
    .ignoresSafeArea(edges: .top)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func caughtUp(canFollow: Bool) -> some View {
    ShadowCallout(
      Text("You’re caught up", tableName: "Reader"), message: Text("New chapters appear here when the novel updates.", tableName: "Reader"), intent: .success,
      systemImage: "checkmark.circle", dismiss: ShadowCalloutDismiss(Text("Dismiss", tableName: "Reader")) { model.finish = nil },
      identifier: ReaderAccessibilityID.caughtUp
    ) {
      if canFollow {
        Button {
          Task { await model.follow() }
        } label: {
          Text("Follow for Updates", tableName: "Reader")
        }
        .accessibilityIdentifier(ReaderAccessibilityID.caughtUpFollow)
      }
    }
    .frame(maxWidth: ShadowMetrics.readableWidth)
    .padding(Spacing.space4)
  }

  @ViewBuilder
  private func sheetContent(_ sheet: ReaderSheet) -> some View {
    switch sheet {
    case .appearance: AppearanceSheet(model: model) { palette(for: $0) }
    case .contents: ContentsSheet(model: model)
    case .bookmarks: BookmarksSheet(model: model)
    case .wiki: WikiSheet(model: model)
    }
  }

  private var conflictShown: Binding<Bool> {
    Binding(
      get: { model.conflict != nil },
      set: { isShown in
        guard !isShown, let prompt = model.conflict else { return }
        Task { await model.answer(prompt, jump: false) }
      })
  }

  private var conflictTitle: Text {
    guard let prompt = model.conflict else { return Text(verbatim: "") }
    return Text("Continue from Chapter \(prompt.remoteChapterNumber)?", tableName: "Reader")
  }

  private func palette(for theme: ReaderTheme) -> ReaderPalette {
    ReaderPalette.resolve(theme, scheme: appScheme, increasedContrast: contrast == .increased)
  }

  private func style(palette: ReaderPalette) -> ChapterStyle {
    ChapterStyle(
      appearance: model.appearance, baseSize: ReaderFonts.baseSize(dynamicBody: bodySize), direction: model.book?.direction ?? .ltr, language: model.book?.language,
      palette: palette)
  }

  /// The vertical inset never shrinks when the controls hide, so hiding the status bar does not move the text.
  private func insets(for geometry: GeometryProxy) -> CGSize {
    let width = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
    let horizontal = max(model.appearance.margin + max(geometry.safeAreaInsets.leading, geometry.safeAreaInsets.trailing), (width - ShadowMetrics.readableWidth) / 2)
    let vertical = max(geometry.safeAreaInsets.top, geometry.safeAreaInsets.bottom, reservedInset) + Spacing.space4
    return CGSize(width: horizontal.rounded(), height: vertical.rounded())
  }

  /// Where the line being read stands: below the status bar, and below the top bar while it shows.
  private func clearance(in geometry: GeometryProxy, insets: CGSize) -> CGFloat {
    guard model.chrome.showsControls else { return insets.height }
    return max(insets.height, (geometry.safeAreaInsets.top + topBarHeight + Spacing.space4).rounded())
  }

  private func reserve(_ geometry: GeometryProxy) {
    reservedInset = max(reservedInset, geometry.safeAreaInsets.top, geometry.safeAreaInsets.bottom)
  }

  private var isPagedRightToLeft: Bool {
    model.appearance.mode == .paged && model.book?.direction == .rtl
  }

  private var showsTapZoneHint: Bool {
    model.showsTapZoneHint && model.appearance.mode == .paged && model.appearance.tapZones != .off
  }

  private func tapped(at point: CGPoint, in size: CGSize) {
    if showsTapZoneHint { model.dismissTapZoneHint() }
    let action = TapZones.action(at: point, in: size, layout: model.appearance.tapZones, mode: model.appearance.mode, isRightToLeft: isPagedRightToLeft)
    guard let move = model.chrome.handle(action) else { return }
    self.move(by: move == .forward ? 1 : -1)
  }

  private func perform(_ command: ReaderKeyCommand) {
    let step = command.step(isRightToLeft: isPagedRightToLeft)
    guard command.turnsChapter(in: model.appearance.mode) else { return move(by: step) }
    guard model.phase == .ready, model.chrome.sheet == nil else { return }
    model.chrome.hide()
    Task {
      if step > 0 { await model.goToNextChapter(intent: .chosen) } else { await model.goToPreviousChapter(intent: .chosen) }
    }
  }

  private func move(by step: Int) {
    guard model.phase == .ready, model.chrome.sheet == nil else { return }
    model.userMoved()
    model.chrome.hide()
    switch model.appearance.mode {
    case .paged: turn = PageTurn(step: step)
    case .scroll, .chapter: controller.page(by: step)
    }
  }

  private func close() {
    Task { await model.flush() }
    if let onClose { onClose() } else { dismiss() }
  }
}

enum ReaderKeyPresses {
  static func command(key: KeyEquivalent, modifiers: EventModifiers) -> ReaderKeyCommand? {
    let held = modifiers.intersection([.shift, .control, .option, .command])
    if key == .space, held.isSubset(of: .shift) { return held.contains(.shift) ? .back : .forward }
    guard held.isEmpty else { return nil }
    switch key {
    case .rightArrow: return .right
    case .leftArrow: return .left
    case .pageDown, KeyEquivalent("j"): return .forward
    case .pageUp, KeyEquivalent("k"): return .back
    default: return nil
    }
  }
}
