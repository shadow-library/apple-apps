import Foundation
import ReaderCore
import SwiftUI
import UniformTypeIdentifiers

/// A picture on its way out of the library: the very bytes that were downloaded, under the name it is shown with.
nonisolated struct PictureFile: FileDocument {
  static let readableContentTypes: [UTType] = [.image]
  private static let longestName = 80

  let name: String
  let type: UTType
  let data: Data

  init(data: Data, label: String) {
    self.data = data
    type = BookImageType(sniffing: data).flatMap { UTType(mimeType: $0.rawValue) } ?? .image
    let words = label.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)).joined(separator: "-")
    let trimmed = String(words.prefix(Self.longestName)).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".-")))
    let stem = trimmed.isEmpty ? String(localized: "Picture", table: "Reader") : trimmed
    name = type.preferredFilenameExtension.map { "\(stem).\($0)" } ?? stem
  }

  init(configuration: ReadConfiguration) throws {
    self.init(data: configuration.file.regularFileContents ?? Data(), label: configuration.file.filename ?? "")
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }

  /// In a folder of its own, so that the share sheet offers it by this name.
  @concurrent
  func writeForSharing() async throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "shared-picture-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: name)
    try data.write(to: file, options: .atomic)
    return file
  }
}
