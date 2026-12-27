import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// Where an import begins: files or a folder, picked or dropped, and what they may be.
struct ImportChooser: View {
  enum Pick { case files, folder }

  let choose: ([URL]) -> Void
  let refuse: (any Error) -> Void
  @State private var isPickingFiles = false
  @State private var isPickingFolder = false
  /// Another app is still handing over what was dropped.
  @State private var isReceiving = false

  var body: some View {
    // On iPhone and iPad a list is reported to take no files from other apps, so this is none.
    ScrollView {
      VStack(spacing: Spacing.space6) {
        start
        offer
      }
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .shadowSheetGutter()
      .frame(maxWidth: .infinity)
    }
    #if !os(macOS)
      .contentMargins(.vertical, Spacing.space4, for: .scrollContent)
      .background(ShadowColor.surfaceApp)
    #endif
    .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.data], allowsMultipleSelection: true, onCompletion: take)
    .background { Color.clear.fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: true, onCompletion: take) }
  }

  private var start: some View {
    ShadowFileDropZone(of: DroppedFiles.types, onDrop: receive) { _ in
      VStack(spacing: Spacing.space4) {
        ShadowSymbolTile(systemImage: "square.and.arrow.down", size: .large)
        Text("Choose files or a folder, or drop them here.", tableName: "Import")
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPrimary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: Spacing.space3) { buttons.fixedSize() }
          VStack(spacing: Spacing.space3) { buttons }
        }
        .disabled(isReceiving)
        if isReceiving { ProgressView().controlSize(.small).accessibilityLabel(Text("Opening the files", tableName: "Import")) }
      }
    }
  }

  private var offer: some View {
    ShadowGroupedSection {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        kind(
          "square.and.arrow.down.on.square", Text("Notion", tableName: "Import"),
          Text(
            "Export your workspace there as HTML with its subpages, and choose the archive as it is. Markdown & CSV comes in without icons, covers and colors.",
            tableName: "Import"))
        kind(
          "doc.richtext", Text("Notes and web pages", tableName: "Import"),
          Text("Markdown, HTML and plain text. A folder comes in with its links, pictures and subfolders.", tableName: "Import"))
        kind("tablecells", Text("Tables", tableName: "Import"), Text("Each CSV or TSV file becomes a database.", tableName: "Import"))
        kind("paperclip", Text("Pictures and other files", tableName: "Import"), Text("They come in as attachments on a page.", tableName: "Import"))
        kind("doc.zipper", Text("Shadow Folio", tableName: "Import"), Text("Saved pages are added, and a backup can be restored.", tableName: "Import"))
      }
      .padding(ShadowCardMetrics().padding)
    } header: {
      ShadowSectionHeader(Text("What you can import", tableName: "Import"))
    } footer: {
      ShadowSectionFooter(Text("Nothing is added before you have seen what it is.", tableName: "Import"))
    }
  }

  @ViewBuilder
  private var buttons: some View {
    Button {
      pick(.files)
    } label: {
      Text("Choose Files…", tableName: "Import")
    }
    .buttonStyle(.shadowFilled)
    .accessibilityIdentifier(ImportAccessibilityID.chooseFiles)
    Button {
      pick(.folder)
    } label: {
      Text("Choose Folder…", tableName: "Import")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(ImportAccessibilityID.chooseFolder)
  }

  private func kind(_ systemImage: String, _ title: Text, _ detail: Text) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
      Image(systemName: systemImage).foregroundStyle(ShadowColor.accentText).frame(minWidth: Spacing.space6).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        title.shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        detail.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }

  private func receive(_ providers: [NSItemProvider]) -> Bool {
    guard !isReceiving, let dropped = DroppedFiles(providers) else { return false }
    isReceiving = true
    Task {
      choose(await dropped.urls())
      isReceiving = false
    }
    return true
  }

  private func pick(_ pick: Pick) {
    #if DEBUG
      if FolioUITestMode.current != nil { return take(Result { try FolioUITestImportSource.urls(pick) }) }
    #endif
    switch pick {
    case .files: isPickingFiles = true
    case .folder: isPickingFolder = true
    }
  }

  private func take(_ picked: Result<[URL], any Error>) {
    switch picked {
    case .success(let urls): if !urls.isEmpty { choose(urls) }
    case .failure(let error): refuse(error)
    }
  }
}
