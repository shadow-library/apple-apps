import FolioCore
import Foundation
import UniformTypeIdentifiers

/// Files dropped from outside, for the import sheet.
@MainActor
enum DroppedFiles {
  #if os(macOS)
    static let types: [UTType] = [.fileURL]

    static func urls(from providers: [NSItemProvider]) async -> [URL] {
      var urls = [URL]()
      for provider in providers {
        let url: URL? = await withCheckedContinuation { continuation in
          _ = provider.loadObject(ofClass: URL.self) { @Sendable url, _ in continuation.resume(returning: url) }
        }
        if let url, url.isFileURL { urls.append(url) }
      }
      return urls
    }
  #else
    /// Another app hands over a file by what is in it, not by its place.
    static let types: [UTType] = [
      UTType(exportedAs: "com.shadow.apps.folio.backup"), UTType(exportedAs: "com.shadow.apps.folio.pages"), .zip, .folder, .html, .commaSeparatedText,
      .tabSeparatedText, .plainText,
    ]

    static func urls(from providers: [NSItemProvider]) async -> [URL] {
      var urls = [URL]()
      for provider in providers {
        guard let type = types.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else { continue }
        let url: URL? = await withCheckedContinuation { continuation in
          _ = provider.loadFileRepresentation(for: type, openInPlace: false) { @Sendable file, _, _ in continuation.resume(returning: file.flatMap(kept)) }
        }
        if let url { urls.append(url) }
      }
      return urls
    }

    /// The file is only lent until the system's callback returns.
    nonisolated private static func kept(_ file: URL) -> URL? {
      let folder = FileManager.default.temporaryDirectory.appending(path: "Dropped/\(UUID().uuidString)", directoryHint: .isDirectory)
      let copy = folder.appending(path: file.lastPathComponent)
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
      } catch {
        return nil
      }
    }
  #endif
}
