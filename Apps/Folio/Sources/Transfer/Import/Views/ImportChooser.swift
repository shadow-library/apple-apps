import FolioCore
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
  @State private var isTargeted = false
  /// Another app is still handing over what was dropped.
  @State private var isReceiving = false

  var body: some View {
    List {
      Section { start }
      Section {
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
      } header: {
        ShadowSectionHeader(Text("What you can import", tableName: "Import"))
      } footer: {
        Text("Nothing is added before you have seen what it is.", tableName: "Import")
      }
    }
    .shadowListStyle(.grouped)
    .overlay {
      if isTargeted { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2).allowsHitTesting(false) }
    }
    .shadowAnimation(.fast, value: isTargeted)
    .onDrop(of: DroppedFiles.types, isTargeted: $isTargeted) { providers in
      guard !providers.isEmpty, !isReceiving else { return false }
      isReceiving = true
      Task {
        let urls = await DroppedFiles.urls(from: providers)
        isReceiving = false
        if urls.isEmpty { refuse(FolioError(.importFile, "Nothing that was dropped could be read.")) } else { choose(urls) }
      }
      return true
    }
    .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.data], allowsMultipleSelection: true, onCompletion: take)
    .background { Color.clear.fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: true, onCompletion: take) }
  }

  private var start: some View {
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
      if isReceiving { ProgressView().controlSize(.small).accessibilityLabel(Text("Opening the files…", tableName: "Import")) }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, Spacing.space4)
    .listRowSeparator(.hidden)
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
    .padding(.vertical, Spacing.space1)
    .accessibilityElement(children: .combine)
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
