import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A page, whatever it is: a text, a folder or a database.
struct PageScreen: View {
  let page: PageID
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { OpenPage(page: page, services: services, window: window).id(page) }
}

private struct OpenPage: View {
  @State private var model: PageModel
  @Environment(\.undoManager) private var undoManager
  @Environment(\.scenePhase) private var scenePhase

  init(page: PageID, services: FolioServices, window: FolioWindowModel) {
    _model = State(initialValue: PageModel(page: page, services: services, window: window))
  }

  var body: some View {
    content
      // Without a least height, a page that cannot shrink would stretch the window's content instead.
      .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
      .shadowScreen(.pushed)
      .task(id: model.attempts) { await model.follow() }
      .onChange(of: undoManager, initial: true) { model.window.steps.manager = undoManager }
      .onChange(of: scenePhase) { _, phase in if phase != .active { model.rememberPlace() } }
      .onAppear { model.appear() }
      .onDisappear { model.leave() }
  }

  @ViewBuilder
  private var content: some View {
    switch model.contents.state {
    case .loading: PageLoading()
    case .failed(let failure):
      ShadowContentUnavailable(
        Text("This page could not be opened", tableName: "Page"), kind: .error, message: Text(verbatim: failure.headline), identifier: PageAccessibilityID.failure
      ) {
        Button {
          model.tryAgain()
        } label: {
          Text("Try Again", tableName: "Page")
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(PageAccessibilityID.tryAgain)
      }
    case .loaded(nil): gone
    case .loaded(let contents?): if contents.header.standing == .absent { gone } else { LoadedPage(model: model, contents: contents) }
    }
  }

  private var gone: some View {
    ShadowContentUnavailable(
      Text("This page is gone", tableName: "Page"), systemImage: "doc.questionmark",
      message: Text("It was deleted, here or on another device, or it has not arrived on this one yet.", tableName: "Page"), identifier: PageAccessibilityID.gone
    ) {
      Button {
        model.navigator.open(.home)
      } label: {
        Text("Go Home", tableName: "Page")
      }
      .buttonStyle(.shadowFilled)
      .accessibilityIdentifier(PageAccessibilityID.goneHome)
    }
    .task { await model.goOnWithSuccessor() }
  }
}

/// A page is there in a moment, so that it is loading is said only when it takes longer.
struct PageLoading: View {
  var extent = ShadowLoading.Extent.fill
  @State private var isLong = false

  var body: some View {
    ZStack { if isLong { ShadowLoading(Text("Opening the page", tableName: "Page"), extent: extent) } }
      .task {
        try? await Task.sleep(for: .milliseconds(400))
        if !Task.isCancelled { isLong = true }
      }
  }
}

private struct LoadedPage: View {
  let model: PageModel
  let contents: PageContents
  @State private var isShown = false
  @State private var isInfoShown = false
  @State private var isSheetShown = false
  @SceneStorage("com.shadow.apps.folio.page.outline") private var isInspectorShown = false
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.appearsActive) private var appearsActive

  private var header: PageHeader { contents.header }
  private var isCompact: Bool { sizeClass == .compact }
  private var outline: Binding<Bool> { usesSheet ? $isSheetShown : $isInspectorShown }
  /// A template's screen has no button that would close the column again.
  private var usesSheet: Bool { isCompact || isEmbedded }
  /// Inside the template's own screen, which has a title and buttons already.
  private var isEmbedded: Bool { if case .template(let template) = header.standing { model.navigator.place == .template(template) } else { false } }

  var body: some View {
    screen
      .modifier(WindowTitle(title: isEmbedded ? nil : model.title))
      .toolbar {
        PageToolbar(model: model, contents: contents, isCompact: isCompact, isEmbedded: isEmbedded, isOutlineShown: outline, isInfoShown: $isInfoShown)
      }
      .modifier(CoverPickers(model: model))
      .focusedSceneValue(\.folioPage, pageCommands)
      .focusedSceneValue(\.folioEditor, editorCommands)
      .task(id: header.standing == .live) { if header.standing == .live { await model.noteOpened() } }
      .onAppear { isShown = true }
      .onDisappear { isShown = false }
  }

  @ViewBuilder
  private var screen: some View {
    switch header.page.variant.known {
    case .page: text
    case .folder: PageFolderView(model: model, contents: contents)
    case .database: PageDatabaseView(model: model, contents: contents)
    case nil:
      ShadowContentUnavailable(
        Text(NewerVersion.name), systemImage: NewerVersion.symbol, message: Text(NewerVersion.note),
        identifier: PageAccessibilityID.newer)
    }
  }

  private var text: some View {
    ZStack {
      if let editor = model.editor {
        PageTextView(model: model, editor: editor, contents: contents)
          .safeAreaBar(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
              SaveFailureBar(model: model, editor: editor)
              if model.find.isShown, !isCompact { find }
            }
          }
          .safeAreaBar(edge: .bottom, spacing: 0) { if model.find.isShown, isCompact { find } }
          .editorRequests(of: editor, in: model.view)
          .onChange(of: isShown && appearsActive, initial: true) { _, isActive in if isActive { editor.activate(model.view) } }
          .environment(model.commands)
          .inspector(isPresented: usesSheet ? .constant(false) : $isInspectorShown) {
            PageOutlinePanel(model: model, editor: editor) {}.shadowColumnWidth(.inspector)
          }
          .sheet(isPresented: $isSheetShown) { PageOutlineSheet(model: model, editor: editor) }
      }
    }
    .task { await model.openText(isEditable: model.contents.state.value??.header.isEditable ?? false) }
  }

  private var find: some View {
    FindBar(find: model.find, isCompact: isCompact) { count in
      if count > 0 { model.window.say(LocalizedStringResource("\(count) replaced.", table: "Page"), systemImage: "arrow.2.squarepath") }
    }
  }

  // A page below another one in the stack is still there, and its menus must not be.

  private var pageCommands: PageCommandTarget? {
    guard isShown, header.page.variant == .page, model.editor?.phase == .ready else { return nil }
    return PageCommandTarget(page: model.page, find: { model.showFind() }, findNext: { model.findNext() }, findPrevious: { model.findPrevious() })
  }

  private var editorCommands: EditorCommandTarget? {
    guard isShown, header.isEditable, header.page.variant == .page, let editor = model.editor, editor.phase == .ready else { return nil }
    return model.commands.target(for: editor, in: model.view)
  }
}

/// The page's title in the window's bar, on its own so that typing it draws nothing else anew.
private struct WindowTitle: ViewModifier {
  let title: PageField?

  func body(content: Content) -> some View {
    if let title { content.navigationTitle(Text(verbatim: PageTitle.shown(title.text))) } else { content }
  }
}
