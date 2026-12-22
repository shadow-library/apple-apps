import NovelForgeCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ChapterView: View {
  let context: NovelContext
  let chapter: Int
  @Environment(ReaderModel.self) private var model
  @State private var observer = ReadObserver<ChapterContent>()
  @State private var generation = 0
  @State private var editing = false
  @State private var importing = false
  @State private var openedEmptyDraft = false
  @State private var commenting = false
  @State private var checking = false
  @State private var listing = ReadObserver<ChapterList>()
  @State private var images: ImagesModel
  @State private var placingImage = false
  #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  init(context: NovelContext, chapter: Int) {
    self.context = context
    self.chapter = chapter
    _images = State(initialValue: ImagesModel(context: context))
  }

  var body: some View {
    content
      .navigationTitle(ChapterDisplay.heading(chapter))
      .task(id: generation) {
        let store = context.store
        let locator = ChapterLocator(novel: context.novel, chapter: chapter)
        await observer.run { store.observe(ChapterContent.self, locator) }
      }
      .task(id: isMissing) {
        guard isMissing else { return }
        let store = context.store
        let novel = context.novel
        await listing.run { store.observe(ChapterList.self, novel) }
      }
      .onChange(of: observer.state) {
        sync()
        openEmptyDraft()
      }
      .task { await images.observe() }
      .onDisappear { leave() }
      .fileImporter(isPresented: $importing, allowedContentTypes: DraftImportTypes.allowed) { result in
        Task { await importFile(result) }
      }
      .alert(
        Text(verbatim: model.failure?.error.headline ?? ""), isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
      ) {
        Button {
          model.failure = nil
        } label: {
          Text("OK", tableName: "Reader")
        }
      }
  }

  private var isMissing: Bool {
    guard case .loaded(let loaded) = observer.state, case .missing = loaded.body else { return false }
    return true
  }

  private var chapterListing: ChapterListing {
    switch listing.state {
    case .loading: .pending
    case .failed: .unavailable
    case .loaded(let list): list.rows.value.map { .ready(nextWritable: ChapterOutline.nextWritable(in: $0)) } ?? .unavailable
    }
  }

  @ViewBuilder
  private var content: some View {
    switch observer.state {
    case .loading:
      ShadowLoading(Text("Loading the chapter", tableName: "Reader"))
    case .failed(let error):
      ShadowContentUnavailable(Text("This chapter could not be read", tableName: "Reader"), systemImage: "exclamationmark.triangle", message: error.text) {
        Button {
          generation += 1
        } label: {
          Text("Try Again", tableName: "Reader")
        }
      }
      .fillingSurface()
    case .loaded(let loaded):
      page(loaded)
    }
  }

  @ViewBuilder
  private func page(_ loaded: ChapterContent) -> some View {
    if let editor = model.existingEditor(for: chapter), editor.isOpen(editing: editing, over: loaded.body) {
      editorPage(loaded, editor: editor)
    } else {
      pageBody(of: loaded)
    }
  }

  @ViewBuilder
  private func pageBody(of loaded: ChapterContent) -> some View {
    switch loaded.body {
    case .missing:
      missingPage(loaded)
    case .unreadable:
      ShadowContentUnavailable(
        Text("This chapter cannot be read", tableName: "Reader"), systemImage: "lock",
        message: Text("It is stored in a form this version of Novel Forge does not understand.", tableName: "Reader")
      )
      .fillingSurface()
    case .final(let final):
      reading(loaded, title: final.title, markdown: final.body, note: final.note, amended: final.amended)
    case .draft(let draft):
      draftPage(loaded, draft: draft)
    }
  }

  private func missingPage(_ loaded: ChapterContent) -> some View {
    ScrollView {
      VStack(spacing: Spacing.space6) {
        missingNotice(MissingChapter(row: loaded.row, chapter: chapter, listing: chapterListing))
        if loaded.row != nil { ChapterWorkspaceStrip(context: context, chapter: chapter, row: loaded.row) }
        GenerationControls(context: context, chapter: chapter, row: loaded.row)
        keptCallout(loaded)
      }
      .padding(Spacing.space6)
      .frame(maxWidth: 720)
      .frame(maxWidth: .infinity)
    }
    .shadowScreen(.pushed)
  }

  @ViewBuilder
  private func missingNotice(_ kind: MissingChapter) -> some View {
    switch kind {
    case .pending:
      ShadowLoading(Text("Loading the chapter", tableName: "Reader"), extent: .section)
    case .undetermined:
      ShadowContentUnavailable(
        Text("This chapter has no draft on this device", tableName: "Reader"), systemImage: "text.book.closed",
        message: Text("Chapters are not up to date on this device yet. Try again after syncing.", tableName: "Reader"))
    case .unstarted:
      ShadowContentUnavailable(Text("Chapter \(chapter) has not been started", tableName: "Reader"), systemImage: "square.and.pencil") {
        Button {
          Task { _ = await model.startNext() }
        } label: {
          Text("Start Chapter \(chapter)", tableName: "Reader")
        }
        .disabled(model.isStarting)
      }
    case .awaitingDraft:
      ShadowContentUnavailable(
        Text("Chapter \(chapter) has no draft yet", tableName: "Reader"), systemImage: "text.book.closed",
        message: Text("It has a plan. Generate a draft from it below.", tableName: "Reader"), identifier: ChapterAccessibilityID.readerAwaitingDraft)
    case .removed:
      ShadowContentUnavailable(
        Text("Chapter not found", tableName: "Reader"), systemImage: "text.book.closed", message: Text("It may have been removed on another device.", tableName: "Reader"))
    }
  }

  @ViewBuilder
  private func keptCallout(_ loaded: ChapterContent) -> some View {
    if let kept = loaded.kept {
      KeptTextCallout(kept: kept) { await model.discardKept(in: chapter) }
    }
  }

  private func draftPage(_ loaded: ChapterContent, draft: ChapterContent.Draft) -> some View {
    let text = model.existingEditor(for: chapter)?.text ?? draft.editable
    return reading(loaded, title: text.title, markdown: text.body, note: nil, amended: false)
      .toolbar { readingToolbar(draft) }
      .sheet(isPresented: $commenting) { ChatPassageCommentSheet(context: context, chapter: chapter) }
  }

  private func reading(_ loaded: ChapterContent, title: String?, markdown: String, note: String?, amended: Bool) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space6) {
        header(loaded, title: title, amended: amended)
        ChapterWorkspaceStrip(context: context, chapter: chapter, row: loaded.row)
        GenerationControls(context: context, chapter: chapter, row: loaded.row)
        ChapterFinalizeBar(context: context, content: loaded)
        stateCallouts(loaded)
        keptCallout(loaded)
        unplacedScenes(in: markdown)
        ProseView(markdown: markdown, keepsLineBreaks: false, images: images.urls)
        if let note = ChapterDisplay.title(note) {
          ShadowCallout(Text("Author’s note", tableName: "Reader"), message: Text(verbatim: note), intent: .info) { EmptyView() }
        }
      }
      .padding(Spacing.space6)
      .frame(maxWidth: 720, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .center)
    }
    .shadowScreen(.pushed)
    .chapterTextActions(context: context, chapter: chapter, body: loaded.body)
    .toolbar {
      ToolbarItem(placement: checksPlacement) {
        Button {
          checking = true
        } label: {
          Label(title: { Text("Checks", tableName: "Checks") }, icon: { Image(systemName: "checklist") })
        }
        .shadowBarItem()
        .accessibilityIdentifier(ChapterAccessibilityID.chapterChecks)
      }
    }
    .sheet(isPresented: $checking) {
      ChecksSheet(context: context, chapter: chapter, isApproved: loaded.row?.review == .approved, reloadToken: ChecksSheet.reloadToken(loaded.body))
    }
    .chapterDetails(context: context, chapter: chapter)
  }

  /// A reading app shows a scene its chapter does not place at the start, so this page does too.
  @ViewBuilder
  private func unplacedScenes(in markdown: String) -> some View {
    let placed = Set(ImageMarkup.images(in: markdown))
    ForEach(images.list.scenes(of: chapter).filter { !placed.contains($0.image) }, id: \.image) { scene in
      ProseImage(caption: scene.caption ?? "", url: images.urls[scene.image])
    }
  }

  /// An iPhone moves a crowded bar's trailing items into the system overflow menu, which drops their ids.
  private var checksPlacement: ToolbarItemPlacement {
    #if os(iOS)
      horizontalSizeClass == .compact ? .bottomBar : .automatic
    #else
      .automatic
    #endif
  }

  private func header(_ loaded: ChapterContent, title: String?, amended: Bool) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack(spacing: Spacing.space3) {
        ChapterDisplay.heading(chapter).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        if amended { Text("Amended", tableName: "Reader").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary) }
      }
      if let title = ChapterDisplay.title(title) {
        Text(verbatim: title).shadowFont(.largeTitle).foregroundStyle(ShadowColor.textPrimary)
      } else {
        Text("Untitled chapter", tableName: "Reader").shadowFont(.largeTitle).foregroundStyle(ShadowColor.textTertiary)
      }
    }
  }

  @ViewBuilder
  private func stateCallouts(_ loaded: ChapterContent) -> some View {
    if let row = loaded.row, row.stage != .final, let stale = row.stale {
      ShadowCallout(Text("This draft is stale", tableName: "Reader"), message: ChapterDisplay.staleReason(stale), intent: .warning) { EmptyView() }
    }
    if loaded.row?.hasUnreadableCanon == true {
      ShadowCallout(Text("Its final text cannot be read by this version", tableName: "Reader"), intent: .warning) { EmptyView() }
    }
  }

  private func editorPage(_ loaded: ChapterContent, editor: ChapterEditorModel) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        ChapterDisplay.heading(chapter).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        stateCallouts(loaded)
        ChapterEditorView(editor: editor) { leaveEditor(editor) }
      }
      .padding(Spacing.space6)
      .frame(maxWidth: 720, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .center)
    }
    .shadowScreen(.pushed)
    .safeAreaBar(edge: formatBarEdge) { ChapterFormatBar(editor: editor) { placingImage = true } }
    .sheet(isPresented: $placingImage) {
      PlaceImageSheet(model: images, chapter: chapter, placed: Set(ImageMarkup.images(in: editor.text.body))) { editor.insert(ImageMarkup.markdown(for: $0)) }
    }
    .onAppear { editing = true }
    .toolbar {
      ToolbarItemGroup {
        Button {
          Task { await editor.save() }
        } label: {
          Label(title: { Text("Save", tableName: "Reader") }, icon: { Image(systemName: "checkmark") })
        }
        .keyboardShortcut("s", modifiers: .command)
        .disabled(!editor.canSave || !editor.isDirty)
        .shadowBarItem()
        .accessibilityIdentifier(ChapterAccessibilityID.editorSave)
        Button {
          Task {
            guard await editor.finish() else { return }
            editing = false
            model.release(chapter)
          }
        } label: {
          Text("Done", tableName: "Reader")
        }
        .disabled(!editor.canSave)
        .shadowBarItem()
        .accessibilityIdentifier(ChapterAccessibilityID.editorDone)
      }
    }
  }

  /// Above the keyboard on a touch screen, under the window's bar on a Mac.
  private var formatBarEdge: VerticalEdge {
    #if os(macOS)
      .top
    #else
      .bottom
    #endif
  }

  @ToolbarContentBuilder
  private func readingToolbar(_ draft: ChapterContent.Draft) -> some ToolbarContent {
    ToolbarItemGroup {
      Button {
        _ = model.editor(for: chapter, draft: draft)
        editing = true
      } label: {
        Label(title: { Text("Edit", tableName: "Reader") }, icon: { Image(systemName: "pencil") })
      }
      .shadowBarItem()
      .accessibilityIdentifier(ChapterAccessibilityID.readerEdit)
      Button {
        commenting = true
      } label: {
        Label(title: { Text("Comment on Passage…", tableName: "ChatComposer") }, icon: { Image(systemName: "text.bubble") })
      }
      .keyboardShortcut("k", modifiers: .command)
      .disabled(draft.editable.body.allSatisfy(\.isWhitespace))
      .shadowBarItem()
      .accessibilityIdentifier(ChapterAccessibilityID.chapterComment)
      NavigationLink(value: ReaderRoute.versions(chapter)) {
        Label(title: { Text("Versions", tableName: "Reader") }, icon: { Image(systemName: "clock.arrow.circlepath") })
      }
      .shadowBarItem()
      .accessibilityIdentifier(ChapterAccessibilityID.chapterVersions)
      Button {
        importing = true
      } label: {
        Label(title: { Text("Import Draft…", tableName: "Reader") }, icon: { Image(systemName: "square.and.arrow.down") })
      }
      .shadowBarItem()
      .accessibilityIdentifier(ChapterAccessibilityID.chapterImportDraft)
    }
  }

  private func leaveEditor(_ editor: ChapterEditorModel) {
    Task {
      await editor.flush()
      editor.leave()
      editing = false
      model.release(chapter)
    }
  }

  private func sync() {
    guard let loaded = observer.state.value, let editor = model.existingEditor(for: chapter) else { return }
    switch loaded.body {
    case .draft(let draft): editor.reconcile(with: draft)
    case .final: editor.reconcileFinal()
    case .missing: editor.reconcileMissing()
    case .unreadable: break
    }
  }

  private func leave() {
    guard let editor = model.existingEditor(for: chapter) else { return }
    let model = model
    let chapter = chapter
    Task {
      _ = await editor.finish()
      model.release(chapter)
    }
  }

  private func openEmptyDraft() {
    guard !editing, !openedEmptyDraft, let loaded = observer.state.value, case .draft(let draft) = loaded.body, draft.editable.body.allSatisfy(\.isWhitespace) else { return }
    _ = model.editor(for: chapter, draft: draft)
    openedEmptyDraft = true
    editing = true
  }

  private func importFile(_ result: Result<URL, any Error>) async {
    switch result {
    case .failure(let error):
      model.fail(error)
    case .success(let url):
      do {
        let prose = try await Task.detached { try DraftFile.read(from: url) }.value
        var revision: String?
        if case .draft(let draft)? = observer.state.value?.body { revision = draft.revision }
        _ = await model.importProse(prose, into: chapter, currentRevision: revision)
      } catch {
        model.failure = ActionFailure(error: DraftImportErrors.presented(error))
      }
    }
  }
}
