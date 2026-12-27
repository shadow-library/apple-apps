import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

extension View {
  /// Carries out what the editor asks for: the sheets and pickers behind `PageEditorModel.request`, put once on the page's screen.
  func editorRequests(of model: PageEditorModel, in view: UUID) -> some View { modifier(EditorRequests(model: model, view: view)) }
}

/// Everything around the blocks of a page that is there once and not in each line: sheets and pickers, the keys while blocks are selected, the bar for choosing blocks,
/// and what becomes of files on their way.
private struct EditorRequests: ViewModifier {
  let model: PageEditorModel
  let view: UUID
  @State private var surface = BlockSurface()
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.openURL) private var openURL
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

  private var context: BlockContext { BlockContext(model: model, surface: surface, view: view, layout: PageLayout(), isCompact: sizeClass == .compact) }

  func body(content: Content) -> some View {
    content
      .environment(surface)
      .background { BlockKeyCatcher(context: context) }
      .safeAreaBar(edge: .bottom) { bar }
      .shadowAnimation(.fast, value: surface.isSelecting)
      .modifier(FilePanels(model: model, surface: surface))
      .modifier(IntakeAlert(intake: model.intake, isActive: isActive))
      .sheet(item: $surface.sheet, onDismiss: returnToText) { sheet in
        BlockSheetView(sheet: sheet, context: context).environment(services).environment(window).environment(surface).shadowTheme()
      }
      .onChange(of: model.request, initial: true) { answer() }
      .onChange(of: model.isEditable) { _, isEditable in if !isEditable { surface.isSelecting = false } }
      .modifier(SurfaceFollower(model: model, surface: surface))
      .onAppear { surface.connect(services: services, window: window, openURL: openURL, openWindow: openWindow, opensWindows: supportsMultipleWindows) }
  }

  private var isActive: Bool { (model.activeView ?? view) == view }

  /// The keyboard goes on where it was before the sheet.
  private func returnToText() {
    if isActive, case .text = model.selection { model.select(model.selection, in: view) }
  }

  private func answer() {
    guard isActive, let request = model.request else { return }
    model.request = nil
    surface.connect(services: services, window: window, openURL: openURL, openWindow: openWindow, opensWindows: supportsMultipleWindows)
    EditorAnswer(context: context, services: services, window: window).take(request)
  }

  @ViewBuilder
  private var bar: some View {
    VStack(spacing: Spacing.space2) {
      if let progress = model.intake.progress { IntakeProgress(progress: progress) { model.intake.stop() } }
      #if os(iOS)
        if surface.isSelecting { SelectBar(context: context) }
      #endif
    }
  }
}

/// Follows what the blocks point to. It is a view of its own so that a change to the page does not lay the page out again.
private struct SurfaceFollower: ViewModifier {
  let model: PageEditorModel
  let surface: BlockSurface
  @Environment(FolioServices.self) private var services

  func body(content: Content) -> some View {
    content.background {
      Color.clear
        .accessibilityHidden(true)
        .onChange(of: model.structure, initial: true) { surface.collectLinks(of: model.editor.tree) }
        .onChange(of: model.selection) { _, selection in if case .text = selection { surface.isSelecting = false } }
        .task(id: surface.linked) { await surface.followLinks(in: services.workspace) }
        .task(id: surface.showsSynced) { if surface.showsSynced { await surface.followSynced(on: model.page, in: services.workspace) } }
        .task { await surface.followTemplate(of: model.page, in: services.workspace) }
    }
  }
}

/// What each request comes to.
@MainActor
struct EditorAnswer {
  let context: BlockContext
  let services: FolioServices
  let window: FolioWindowModel

  private var model: PageEditorModel { context.model }
  private var surface: BlockSurface { context.surface }
  /// The caret's block, or the last one selected.
  private var anchor: BlockID? { model.editor.selection.blockIDs.last }

  func take(_ request: EditorRequest) {
    switch request {
    case .template: chooseTemplate()
    case .need(let need): take(need)
    }
  }

  private func take(_ need: SlashCommand.Need) {
    switch need {
    case .image: surface.chooseFiles(.images, at: .after(anchor))
    case .file: surface.chooseFiles(.files, at: .after(anchor))
    case .bookmark: surface.sheet = .address(nil)
    case .newPage: makePage()
    case .newDatabase: makeDatabase()
    case .page: surface.sheet = .page(.link)
    case .database: surface.sheet = .page(.database)
    case .reusableBlock: surface.sheet = .reusable
    case .condition: surface.sheet = .condition(nil)
    case .mentionPage: surface.sheet = .page(.mention)
    case .mentionDate: surface.sheet = .date
    }
  }

  /// The template's blocks are written after the caret's block, so that has to be stored first.
  private func chooseTemplate() {
    window.perform { [model, window, anchor] in
      await model.flush()
      window.navigator.sheet = .templatePicker(.blocks(model.page, after: anchor))
    }
  }

  private func makePage() {
    window.perform { [context, model, window, anchor] in
      await model.flush()
      let made = try await PageWrites(model.workspace).createPage(PageDraft(), in: .page(model.page))
      var link = Block(.pageLink)
      link.attributes.page = made.page
      context.activated().show(link, at: anchor)
      window.navigator.push(.page(made.page))
    }
  }

  private func makeDatabase() {
    let starter = DatabaseDraft.Starter(
      status: String(localized: "Status", table: "Blocks"), todo: String(localized: "To do", table: "Blocks"), active: String(localized: "In progress", table: "Blocks"),
      done: String(localized: "Done", table: "Blocks"), date: String(localized: "Date", table: "Blocks"))
    let draft = DatabaseDraft(viewName: String(localized: "Table", table: "Blocks"), starter: starter)
    window.perform { [context, model, anchor] in
      await model.flush()
      let made = try await PageWrites(model.workspace).createDatabase(draft, in: .page(model.page))
      var shown = Block(.databaseView)
      shown.attributes.page = made.page
      shown.attributes.view = made.view
      context.activated().show(shown, at: anchor)
    }
  }
}

extension PageEditorModel {
  /// Puts a block that shows something just made after the one it was asked for at, and stores it, so that it is found.
  func show(_ block: Block, at anchor: BlockID?) {
    let spot = anchor.flatMap { editor.tree.contains($0) ? $0 : nil }
    perform { $0.insertBlock(BlockBranch(block), at: spot) }
    saveNow()
  }
}

/// How many of the files asked for are in the workspace.
private struct IntakeProgress: View {
  let progress: AttachmentIntake.Progress
  let stop: () -> Void

  var body: some View {
    HStack(spacing: Spacing.space3) {
      ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))).progressViewStyle(.circular).controlSize(.small)
      Text("Adding files, \(progress.done) of \(progress.total)", tableName: "Blocks").shadowFont(.callout).monospacedDigit()
        .accessibilityIdentifier(BlocksAccessibilityID.progress)
      IconButton(title: Text("Stop", tableName: "Blocks"), systemImage: "xmark", identifier: BlocksAccessibilityID.progressStop, action: stop)
    }
    .padding(.leading, Spacing.space4)
    .padding(.trailing, Spacing.space2)
    .shadowGlass()
    .padding(.bottom, Spacing.space2)
    .accessibilityElement(children: .contain)
  }
}

/// Says once, in the window the owner works in, what could not be added.
private struct IntakeAlert: ViewModifier {
  let intake: AttachmentIntake
  let isActive: Bool

  func body(content: Content) -> some View {
    let problem = isActive && intake.progress == nil ? intake.problems.presented : nil
    content.shadowAlert(
      Text(verbatim: problem?.headline ?? ""), isPresented: Binding(get: { problem != nil }, set: { if !$0 { intake.problems = [] } }), presenting: problem
    ) { _ in
      Button(role: .cancel) {
      } label: {
        Text("OK", tableName: "Blocks")
      }
      .accessibilityIdentifier(BlocksAccessibilityID.problemOK)
    } message: { problem in
      if let detail = problem.detail { Text(verbatim: detail) }
    }
  }
}
