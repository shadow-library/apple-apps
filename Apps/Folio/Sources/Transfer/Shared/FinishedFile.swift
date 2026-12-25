import CoreTransferable
import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// A file made for the owner, waiting to be saved or shared.
nonisolated struct FinishedFile: Sendable, Equatable {
  enum Kind: String, Sendable, CaseIterable {
    case markdown = "md"
    case html, csv, pdf, zip
    case pages = "foliopages"
    case backup = "foliobackup"
  }

  /// Named as the owner should see it, since the share sheet hands on the file itself.
  let url: URL
  let bytes: Int
  let kind: Kind
  /// Holds the folder the file is in, for as long as the file is wanted.
  let folder: TransferFolder?

  init(url: URL, bytes: Int, in folder: TransferFolder?) {
    self.url = url
    self.bytes = bytes
    self.folder = folder
    kind = Kind(rawValue: url.pathExtension.lowercased()) ?? .zip
  }

  var name: String { url.lastPathComponent }

  /// A file that is named for the app, copied under a name for the owner. On the same volume a copy takes no space.
  @concurrent
  static func copy(of url: URL, named name: String, bytes: Int) async throws -> FinishedFile {
    let folder = try TransferFolder()
    let copy = folder.file(name)
    try FileManager.default.copyItem(at: url, to: copy)
    return FinishedFile(url: copy, bytes: bytes, in: folder)
  }

  static func == (first: FinishedFile, second: FinishedFile) -> Bool { first.url == second.url && first.bytes == second.bytes }
}

/// The system asks for a file’s type when the app is built, so each kind of file is a type of its own.
nonisolated protocol FinishedFileType: Sendable {
  static var contentType: UTType { get }
}

nonisolated enum FinishedFileTypes {
  enum Markdown: FinishedFileType {
    static var contentType: UTType { UTType("net.daringfireball.markdown") ?? UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText }
  }
  enum HTML: FinishedFileType { static var contentType: UTType { .html } }
  enum CSV: FinishedFileType { static var contentType: UTType { .commaSeparatedText } }
  enum PDF: FinishedFileType { static var contentType: UTType { .pdf } }
  enum Zip: FinishedFileType { static var contentType: UTType { .zip } }
  enum Pages: FinishedFileType { static var contentType: UTType { UTType(exportedAs: BundleArchive.typeIdentifier) } }
  enum Backup: FinishedFileType { static var contentType: UTType { UTType(exportedAs: BackupExporter.typeIdentifier) } }
}

/// For the save panel alone. From the share sheet, Save to Files is reported to close without saving when it is offered nothing but a file representation.
nonisolated struct TypedFile<FileType: FinishedFileType>: Transferable, Sendable {
  let file: FinishedFile

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: FileType.contentType) { SentTransferredFile($0.file.url) }
      .suggestedFileName { $0.file.name }
  }
}

/// Save and Share for a finished file. Saving again and to another place is fine: the file stays until its screen goes.
struct FinishedFileActions: View {
  let file: FinishedFile
  /// Asks where to save as soon as it shows, when the owner has asked for a file to keep.
  var opensSavePanel = false
  let identifiers: Identifiers

  struct Identifiers {
    let save: String
    let share: String
    let failure: String
  }

  var body: some View {
    switch file.kind {
    case .markdown: buttons(FinishedFileTypes.Markdown.self)
    case .html: buttons(FinishedFileTypes.HTML.self)
    case .csv: buttons(FinishedFileTypes.CSV.self)
    case .pdf: buttons(FinishedFileTypes.PDF.self)
    case .zip: buttons(FinishedFileTypes.Zip.self)
    case .pages: buttons(FinishedFileTypes.Pages.self)
    case .backup: buttons(FinishedFileTypes.Backup.self)
    }
  }

  private func buttons<FileType: FinishedFileType>(_: FileType.Type) -> some View {
    TypedFileActions(file: TypedFile<FileType>(file: file), opensSavePanel: opensSavePanel, identifiers: identifiers)
  }
}

private struct TypedFileActions<FileType: FinishedFileType>: View {
  let file: TypedFile<FileType>
  let opensSavePanel: Bool
  let identifiers: FinishedFileActions.Identifiers
  @State private var isSaving = false
  @State private var hasAsked = false
  @State private var outcome: Bool?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: Spacing.space3) { buttons }
        VStack(alignment: .leading, spacing: Spacing.space2) { buttons }
      }
      switch outcome {
      case true:
        Label(title: { Text("Saved", tableName: "Transfer") }, icon: { Image(systemName: "checkmark") })
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
      case false:
        ShadowValidationMessage(Text("The file could not be saved there. Choose another place.", tableName: "Transfer"), identifier: identifiers.failure)
      default: EmptyView()
      }
    }
    .fileExporter(isPresented: $isSaving, item: file, contentTypes: [FileType.contentType], defaultFilename: file.file.name) { result in
      switch result {
      case .success: outcome = true
      case .failure(let error): if (error as? CocoaError)?.code != .userCancelled { outcome = false }
      }
    }
    .onAppear {
      guard opensSavePanel, !hasAsked else { return }
      hasAsked = true
      isSaving = true
    }
  }

  @ViewBuilder
  private var buttons: some View {
    Button {
      outcome = nil
      isSaving = true
    } label: {
      Label(title: { Text("Save…", tableName: "Transfer") }, icon: { Image(systemName: "square.and.arrow.down") })
    }
    .buttonStyle(.shadowFilled)
    .accessibilityIdentifier(identifiers.save)
    ShareLink(item: file.file.url, preview: SharePreview(Text(verbatim: file.file.name))) {
      Label(title: { Text("Share…", tableName: "Transfer") }, icon: { Image(systemName: "square.and.arrow.up") })
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(identifiers.share)
  }
}
