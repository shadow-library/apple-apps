import CoreTransferable
import FolioCore
import PhotosUI
import QuickLook
import ShadowDesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// The system's own panels for a page: choosing pictures and files, looking at one, and keeping a copy of it elsewhere.
struct FilePanels: ViewModifier {
  let model: PageEditorModel
  @Bindable var surface: BlockSurface
  #if os(iOS)
    @State private var picked: [PhotosPickerItem] = []
  #endif

  func body(content: Content) -> some View {
    content
      .fileImporter(
        isPresented: Binding(get: { surface.fileChoice != nil }, set: { if !$0 { surface.fileChoice = nil } }),
        allowedContentTypes: surface.fileChoice == .images ? [.image] : [.data],
        allowsMultipleSelection: !isReplacing
      ) { result in
        switch result {
        case .success(let urls): model.intake.take(urls.map { .file($0) }, into: model, at: surface.attachmentPlace)
        case .failure(let error): surface.window?.failure = FolioErrors.presented(error, headline: BlockSurface.fileFailure)
        }
      }
      .quickLookPreview($surface.preview)
      .background {
        // A view takes one exporter and one importer each.
        Color.clear.accessibilityHidden(true)
          .fileExporter(
            isPresented: Binding(get: { surface.export != nil }, set: { if !$0 { surface.export = nil } }), document: surface.export.map { CopiedFile(url: $0.url) },
            contentType: .data, defaultFilename: surface.export?.url.lastPathComponent
          ) { result in
            if case .failure(let error) = result {
              surface.window?.failure = FolioErrors.presented(error, headline: { _ in String(localized: "The copy could not be saved.", table: "Blocks") })
            }
          }
      }
      #if os(iOS)
        .photosPicker(
          isPresented: $surface.isChoosingPhotos, selection: $picked, maxSelectionCount: isReplacing ? 1 : 50, selectionBehavior: .ordered, matching: .images,
          preferredItemEncoding: .current
        )
        .onChange(of: picked) { _, items in
          guard !items.isEmpty else { return }
          picked = []
          let sources = items.map { item in
            AttachmentSource.promised {
              guard let picture = try await item.loadTransferable(type: PickedPicture.self) else { throw AttachmentRefusal.unreadable(name: "") }
              return .temporary(picture.url)
            }
          }
          model.intake.take(sources, into: model, at: surface.attachmentPlace)
        }
      #endif
  }

  private var isReplacing: Bool { if case .replacing = surface.attachmentPlace { true } else { false } }
}

/// A picture as the photo library keeps it, copied to a file of ours, since the library's own is gone once it has been handed over.
private nonisolated struct PickedPicture: Transferable {
  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(importedContentType: .image) { received in PickedPicture(url: try ProvidedFile.keep(received.file, named: "")) }
  }
}

/// A file that is copied where the owner chooses, whatever is in it.
private nonisolated struct CopiedFile: FileDocument {
  static let readableContentTypes: [UTType] = [.data]
  let url: URL

  init(url: URL) {
    self.url = url
  }

  init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { try FileWrapper(url: url) }
}
