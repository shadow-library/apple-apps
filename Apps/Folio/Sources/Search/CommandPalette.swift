import Accessibility
import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

#if os(macOS)
  import AppKit
#endif

extension View {
  /// Open Quickly, over everything in the window.
  func commandPalette(isPresented: Binding<Bool>) -> some View { modifier(CommandPaletteModifier(isPresented: isPresented)) }
}

private struct CommandPaletteModifier: ViewModifier {
  @Binding var isPresented: Bool
  @State private var caret = CaretMemory()
  @Environment(FolioNavigator.self) private var navigator
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .top) {
        ZStack(alignment: .top) {
          if isPresented {
            Color.clear.contentShape(Rectangle()).onTapGesture { close(returningCaret: true) }.accessibilityHidden(true)
            CommandPalette(page: navigator.page, opensWindows: supportsMultipleWindows, close: close(returningCaret:))
              .padding(.horizontal, Spacing.space4)
              .padding(.top, sizeClass == .compact ? Spacing.space2 : ShadowCommandPaletteMetrics().topInset)
              .padding(.bottom, Spacing.space4)
              .transition(reduceMotion ? .opacity : .scale(scale: 0.96, anchor: .top).combined(with: .opacity))
          }
        }
        .animation(.shadow(.normal, reduceMotion: reduceMotion), value: isPresented)
      }
      .onChange(of: isPresented) { _, isPresented in
        guard isPresented else { return }
        // It would wait behind the sheet and come up when that closes.
        if navigator.sheet == nil { caret.note() } else { self.isPresented = false }
      }
      .onChange(of: navigator.sheet) { _, sheet in if sheet != nil { isPresented = false } }
  }

  private func close(returningCaret: Bool) {
    isPresented = false
    if returningCaret { caret.giveBack() } else { caret.forget() }
  }
}

/// Where the caret was before the palette took it, so that closing it goes on with what was being written.
@MainActor
private final class CaretMemory {
  #if os(macOS)
    private weak var responder: NSResponder?
    private weak var window: NSWindow?
  #endif

  func note() {
    #if os(macOS)
      window = NSApp.keyWindow
      responder = window?.firstResponder
      // The editor a window shares between its text fields stands for the field it serves.
      if let editor = responder as? NSTextView, editor.isFieldEditor { responder = editor.delegate as? NSResponder }
      // A field that holds on to the caret would keep it from the palette's own.
      window?.makeFirstResponder(nil)
    #endif
  }

  func giveBack() {
    #if os(macOS)
      guard let window, let responder else { return }
      // After the palette's own field has left the window.
      Task { window.makeFirstResponder(responder) }
      forget()
    #endif
  }

  func forget() {
    #if os(macOS)
      responder = nil
      window = nil
    #endif
  }
}

private struct CommandPalette: View {
  /// Whether the caret goes back to where it was, which it does unless something was chosen.
  let close: (Bool) -> Void
  let opensWindows: Bool
  @State private var model: PaletteModel
  @State private var resultsHeight: CGFloat?
  @FocusState private var isFieldFocused: Bool
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(FolioNavigator.self) private var navigator
  @Environment(\.openWindow) private var openWindow
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
  #if os(macOS)
    @Environment(\.openSettings) private var openSettings
  #endif

  private let metrics = ShadowCommandPaletteMetrics()

  init(page: PageID?, opensWindows: Bool, close: @escaping (Bool) -> Void) {
    self.close = close
    self.opensWindows = opensWindows
    _model = State(initialValue: PaletteModel(page: page, opensWindows: opensWindows))
  }

  var body: some View {
    VStack(spacing: 0) {
      field
      Rectangle().fill(ShadowColor.borderSubtle).frame(height: 1)
      results
    }
    .frame(maxWidth: metrics.width)
    .shadowGlass(.dense, in: RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
    .shadowElevation(.glass)
    .background { newWindowShortcut }
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
    .accessibilityLabel(Text("Open Quickly", tableName: "Search"))
    .accessibilityIdentifier(SearchAccessibilityID.palette)
    .task { await model.load(from: services.workspace) }
    .task { await takeCaret() }
    .task(id: model.text) { await model.match(in: services.workspace) }
    .onChange(of: model.text) { model.forgetOwedRun() }
    .onChange(of: model.answered) { runOwed() }
    .onChange(of: model.cursor.selection) { _, selection in announce(selection) }
  }

  /// Asked for while the palette is still coming in, the caret would stay where it is.
  private func takeCaret() async {
    for _ in 0..<Self.caretAttempts {
      isFieldFocused = true
      try? await Task.sleep(for: .milliseconds(50))
      if Task.isCancelled || hasCaret { return }
      isFieldFocused = false
      await Task.yield()
    }
    isFieldFocused = true
  }

  /// On the Mac the focus state can say so before the window does.
  private var hasCaret: Bool {
    #if os(macOS)
      isFieldFocused && (NSApp.keyWindow?.firstResponder as? NSTextView)?.isFieldEditor == true
    #else
      isFieldFocused
    #endif
  }

  private static let caretAttempts = 8

  private var field: some View {
    HStack(spacing: Spacing.space2) {
      Image(systemName: "magnifyingglass").foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      TextField(Text("Open a page or run a command", tableName: "Search"), text: $model.text)
        .textFieldStyle(.plain)
        .foregroundStyle(ShadowColor.textPrimary)
        .focused($isFieldFocused)
        .focusEffectDisabled()
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
        .submitLabel(.go)
        .onSubmit { runSelection(inNewWindow: false) }
        .onKeyPress(.downArrow) {
          model.moveDown()
          return .handled
        }
        .onKeyPress(.upArrow) {
          model.moveUp()
          return .handled
        }
        #if os(macOS)
          .onExitCommand { close(true) }
        #else
          .onKeyPress(.escape) {
            close(true)
            return .handled
          }
        #endif
        .accessibilityIdentifier(SearchAccessibilityID.paletteField)
      IconButton(title: Text("Close", tableName: "Search"), systemImage: "xmark.circle.fill", identifier: SearchAccessibilityID.paletteClose) { close(true) }
        .foregroundStyle(ShadowColor.textTertiary)
    }
    .shadowFont(.title3)
    .fontWeight(.regular)
    .padding(.horizontal, metrics.horizontalPadding)
    .frame(minHeight: metrics.fieldHeight)
  }

  /// Command-Return. A button takes it before the menu bar does.
  private var newWindowShortcut: some View {
    Button {
      runSelection(inNewWindow: true)
    } label: {
      Text("Open in New Window", tableName: "Search")
    }
    .keyboardShortcut(.return, modifiers: .command)
    .focusable(false)
    .opacity(0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .accessibilityIdentifier(SearchAccessibilityID.paletteNewWindow)
  }

  @ViewBuilder
  private var results: some View {
    if model.sections.isEmpty {
      ShadowLoading(Text("Loading pages", tableName: "Search"), extent: .inline).padding(.vertical, Spacing.space8)
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          rows.onGeometryChange(for: CGFloat.self, of: \.size.height) { resultsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Less where a keyboard leaves less.
        .frame(maxHeight: min(resultsHeight ?? metrics.maximumResultsHeight, metrics.maximumResultsHeight))
        .onChange(of: model.cursor.selection) { _, selection in if let selection { proxy.scrollTo(selection) } }
        .accessibilityIdentifier(SearchAccessibilityID.paletteList)
      }
    }
  }

  private var rows: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let failure = model.failure {
        Text("Your pages can’t be listed: \(failure.headline)", tableName: "Search")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .padding(.horizontal, metrics.horizontalPadding - metrics.listPadding)
          .padding(.vertical, Spacing.space2)
          .accessibilityIdentifier(SearchAccessibilityID.paletteFailed)
      }
      ForEach(model.sections) { section in
        if let title = section.kind.title {
          Text(title)
            .shadowFont(.footnote)
            .foregroundStyle(ShadowColor.textSecondary)
            .padding(.horizontal, metrics.horizontalPadding - metrics.listPadding)
            .padding(.top, Spacing.space2)
            .padding(.bottom, Spacing.space1)
            .accessibilityAddTraits(.isHeader)
        } else {
          Rectangle().fill(ShadowColor.borderSubtle).frame(height: 1).padding(.vertical, Spacing.space1)
        }
        ForEach(section.items) { row($0) }
      }
    }
    .padding(metrics.listPadding)
  }

  private func row(_ item: PaletteItem) -> some View {
    let isSelected = model.cursor.selection == item.id
    return Button {
      run(item, inNewWindow: ClickModifiers.asksForNewWindow)
    } label: {
      PaletteRow(item: item, isSelected: isSelected, metrics: metrics)
    }
    .buttonStyle(.plain)
    .onHover { isHovered in if isHovered { model.point(at: item.id) } }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(SearchAccessibilityID.paletteRow(item))
    .id(item.id)
  }

  private func runSelection(inNewWindow: Bool) {
    guard let item = model.itemToRun(inNewWindow: inNewWindow) else { return }
    run(item, inNewWindow: inNewWindow)
  }

  private func runOwed() {
    guard let inNewWindow = model.owedRun else { return }
    model.forgetOwedRun()
    runSelection(inNewWindow: inNewWindow)
  }

  private func run(_ item: PaletteItem, inNewWindow: Bool) {
    close(false)
    switch item.target {
    case .place(let place, let focus):
      if inNewWindow, opensWindows {
        services.arrival = focus.map { WindowArrival(place: place, focus: $0) }
        openWindow(id: FolioApp.pageWindow, value: place)
      } else {
        navigator.open(place)
        if let focus { navigator.point(to: focus.block, on: focus.page) }
      }
    case .action(let action): run(action)
    case .template(let template, let hasForm): actions.use(template, hasForm: hasForm)
    case .newPage(let title):
      let (workspace, navigator) = (services.workspace, navigator)
      window.perform { navigator.open(.page(try await PageWrites(workspace).createPage(PageDraft(title: title)).page)) }
    case .search(let text):
      window.search.text = text
      navigator.open(.search)
    }
  }

  private var actions: PageActions { PageActions(services: services, window: window) }

  private func run(_ action: PaletteAction) {
    switch action {
    case .newPage: navigator.sheet = .newPage(.workspace)
    case .quickNote: actions.quickNote()
    case .newFromTemplate: navigator.sheet = .templatePicker(.newPage(.workspace))
    case .search: navigator.open(.search)
    case .importFiles: navigator.sheet = .importFiles([])
    case .exportWorkspace: navigator.sheet = .export(.workspace)
    case .home: navigator.open(.home)
    case .templates: navigator.open(.templates)
    case .conflicts: navigator.open(.conflicts)
    case .trash: navigator.open(.trash)
    case .settings:
      #if os(macOS)
        openSettings()
      #else
        navigator.open(.settings)
      #endif
    case .openInNewWindow, .tags, .move, .history, .exportPage: if let page = navigator.page { run(action, on: page) }
    }
  }

  private func run(_ action: PaletteAction, on page: PageID) {
    switch action {
    case .openInNewWindow: openWindow(id: FolioApp.pageWindow, value: FolioPlace.page(page))
    case .tags: navigator.sheet = .tags(page)
    case .move: navigator.sheet = .move([page])
    case .history: navigator.sheet = .history(page)
    case .exportPage: navigator.sheet = .export(.pages([page]))
    default: return
    }
  }

  private func announce(_ selection: String?) {
    guard isVoiceOverRunning, let selection, let item = model.item(selection) else { return }
    AccessibilityNotification.Announcement([item.title, item.subtitle].compactMap(\.self).joined(separator: ", ")).post()
  }
}

private struct PaletteRow: View {
  let item: PaletteItem
  let isSelected: Bool
  let metrics: ShadowCommandPaletteMetrics
  @Environment(\.horizontalSizeClass) private var sizeClass

  /// The Mac fills the row the keys stand on, as its menus do; a touch screen only tints it.
  private var isFilled: Bool { isSelected && ShadowDensity.current == .compact }

  var body: some View {
    HStack(spacing: Spacing.space2) {
      icon.frame(width: metrics.rowHeight * 0.75).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text(MatchText.attributed(item.title, item.marks, tint: isFilled ? nil : ShadowColor.accentText)).lineLimit(1)
        if let subtitle = item.subtitle {
          Text(verbatim: subtitle).shadowFont(.footnote).foregroundStyle(isFilled ? ShadowColor.onAccent : ShadowColor.textSecondary).lineLimit(1).truncationMode(.head)
        }
      }
      Spacer(minLength: Spacing.space2)
      if let shortcut = item.shortcut, sizeClass != .compact {
        Text(verbatim: shortcut).monospacedDigit().foregroundStyle(isFilled ? ShadowColor.onAccent : ShadowColor.textTertiary).accessibilityHidden(true)
      } else if isSelected {
        Image(systemName: "return").foregroundStyle(isFilled ? ShadowColor.onAccent : ShadowColor.textTertiary).accessibilityHidden(true)
      }
    }
    .shadowFont(.body)
    .foregroundStyle(isFilled ? ShadowColor.onAccent : ShadowColor.textPrimary)
    .padding(.horizontal, metrics.horizontalPadding - metrics.listPadding)
    .padding(.vertical, Spacing.space1)
    .frame(minHeight: metrics.rowHeight)
    .background {
      if isSelected { RoundedRectangle(cornerRadius: metrics.rowCornerRadius, style: .continuous).fill(isFilled ? ShadowColor.selectionRow : ShadowColor.bgHover) }
    }
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: item.title))
    .accessibilityValue(Text(verbatim: item.subtitle ?? ""))
  }

  @ViewBuilder
  private var icon: some View {
    switch item.icon {
    case .page(let icon, let variant):
      if isFilled, icon == nil {
        Image(systemName: PageIconView.systemImage(of: variant)).foregroundStyle(ShadowColor.onAccent)
      } else {
        PageIconView(icon: icon, variant: variant, side: Spacing.space5).environment(\.backgroundProminence, isFilled ? .increased : .standard)
      }
    case .symbol(let name): Image(systemName: name)
    }
  }
}
