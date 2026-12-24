import CoreTransferable
import FolioCore
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Where a cover's picture comes from. The bytes are kept as they are; only the size is read, away from the main actor.
nonisolated enum CoverSource {
  case file(URL)
  case photo(PhotosPickerItem)

  func file(for workspace: FolioWorkspace) async throws -> FileReference {
    switch self {
    case .file(let url):
      let isScoped = url.startAccessingSecurityScopedResource()
      defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
      let facts = try await Self.facts(of: .url(url))
      return try await workspace.addFile(contentsOf: url, name: url.lastPathComponent, type: facts.type, size: facts.size)
    case .photo(let item):
      guard let data = try await item.loadTransferable(type: Data.self) else { throw FolioError.unreadablePicture }
      let facts = try await Self.facts(of: .data(data))
      let ending = UTType(facts.type)?.preferredFilenameExtension.map { ".\($0)" } ?? ""
      return try await workspace.addFile(data, name: String(localized: "Cover", table: "Page") + ending, type: facts.type, size: facts.size)
    }
  }

  private enum Content: Sendable {
    case url(URL)
    case data(Data)
  }

  private struct Facts: Sendable {
    let type: String
    let size: (width: Int, height: Int)
  }

  @concurrent
  private static func facts(of content: Content) async throws -> Facts {
    let source =
      switch content {
      case .url(let url): CGImageSourceCreateWithURL(url as CFURL, nil)
      case .data(let data): CGImageSourceCreateWithData(data as CFData, nil)
      }
    guard let source, let type = CGImageSourceGetType(source), let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
    else { throw FolioError.unreadablePicture }
    // From 5 on the picture lies on its side.
    let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
    return Facts(type: type as String, size: isTurned ? (height, width) : (width, height))
  }
}

extension FolioError.Code {
  nonisolated static let unreadablePicture: Self = "folio.page.picture_unreadable"
}

extension FolioError {
  fileprivate nonisolated static var unreadablePicture: FolioError { FolioError(.unreadablePicture, "The picture for the cover cannot be read.") }
}
