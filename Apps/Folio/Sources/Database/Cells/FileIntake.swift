import CoreTransferable
import FolioCore
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Takes files the owner chose into the workspace, off the main actor.
nonisolated enum FileIntake {
  static func isPicture(_ file: FileReference) -> Bool { UTType(file.type)?.conforms(to: .image) == true }

  /// Symbolic for a file without a picture of its own.
  static func symbol(for file: FileReference) -> String {
    guard let type = UTType(file.type) else { return "doc" }
    if type.conforms(to: .image) { return "photo" }
    if type.conforms(to: .audio) { return "waveform" }
    if type.conforms(to: .movie) { return "film" }
    if type.conforms(to: .archive) { return "archivebox" }
    return type.conforms(to: .pdf) ? "doc.richtext" : "doc"
  }

  /// A file from a panel or a drop, which may be readable only while this app asks for it.
  @concurrent
  static func add(_ url: URL, to workspace: FolioWorkspace) async throws -> FileReference {
    let isScoped = url.startAccessingSecurityScopedResource()
    defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
    _ = try url.checkResourceIsReachable()
    let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType ?? UTType(filenameExtension: url.pathExtension) ?? .data
    return try await workspace.addFile(contentsOf: url, name: url.lastPathComponent, type: type.identifier, size: size(CGImageSourceCreateWithURL(url as CFURL, nil), type))
  }

  /// Files dropped by another app. Their copies are deleted once they are in the workspace, or when one of them could not be read.
  @concurrent
  static func add(_ dropped: DroppedFiles, to workspace: FolioWorkspace) async throws -> [FileReference] {
    let files = ImportFiles(await dropped.urls())
    defer { withExtendedLifetime(files) {} }
    var added = [FileReference]()
    for url in files.urls { added.append(try await add(url, to: workspace)) }
    return added
  }

  @concurrent
  static func add(_ photo: PhotosPickerItem, to workspace: FolioWorkspace) async throws -> FileReference? {
    if photo.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }), let movie = try await photo.loadTransferable(type: PickedMovie.self) {
      defer { try? FileManager.default.removeItem(at: movie.url.deletingLastPathComponent()) }
      return try await add(movie.url, to: workspace)
    }
    guard let data = try await photo.loadTransferable(type: Data.self) else { return nil }
    let type = photo.supportedContentTypes.first { $0.conforms(to: .image) || $0.conforms(to: .movie) } ?? .image
    let name = [String(localized: "Photo", table: "Database"), type.preferredFilenameExtension].compactMap(\.self).joined(separator: ".")
    return try await workspace.addFile(data, name: name, type: type.identifier, size: size(CGImageSourceCreateWithData(data as CFData, nil), type))
  }

  /// In pixels, as the picture stands upright.
  private static func size(_ source: CGImageSource?, _ type: UTType) -> (width: Int, height: Int)? {
    guard type.conforms(to: .image), let source, let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int
    else { return nil }
    let turned = (facts[kCGImagePropertyOrientation] as? Int).map { (5...8).contains($0) } ?? false
    return turned ? (height, width) : (width, height)
  }
}

/// A video from the photo library, handed over as a file since it can be larger than what memory holds.
nonisolated struct PickedMovie: Transferable {
  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(importedContentType: .movie) { received in
      let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let copy = folder.appending(path: received.file.lastPathComponent, directoryHint: .notDirectory)
      try FileManager.default.copyItem(at: received.file, to: copy)
      return PickedMovie(url: copy)
    }
  }
}

/// The two pickers a file comes from. They belong to whatever stays on screen while they are open.
struct FileSources: ViewModifier {
  @Binding var isChoosingFiles: Bool
  @Binding var isChoosingPhotos: Bool
  let onFiles: ([URL]) -> Void
  let onPhotos: ([PhotosPickerItem]) -> Void
  let onFailure: (any Error) -> Void
  @State private var photos: [PhotosPickerItem] = []

  func body(content: Content) -> some View {
    content
      .fileImporter(isPresented: $isChoosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
        switch result {
        case .success(let urls): onFiles(urls)
        case .failure(let error): onFailure(error)
        }
      }
      .photosPicker(isPresented: $isChoosingPhotos, selection: $photos, maxSelectionCount: 20)
      .onChange(of: photos) { _, chosen in
        guard !chosen.isEmpty else { return }
        photos = []
        onPhotos(chosen)
      }
  }
}
