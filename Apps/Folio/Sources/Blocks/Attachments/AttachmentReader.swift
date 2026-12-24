import FolioCore
import Foundation
import ImageIO
import ShadowAppShell
import UniformTypeIdentifiers

/// Finds out what a file is before the workspace keeps it, away from the main actor.
nonisolated enum AttachmentReader {
  static let limit = 64 * 1024 * 1024

  @concurrent
  static func read(_ source: AttachmentSource, _ keep: @Sendable (AttachmentDraft) async throws -> FileReference) async throws -> FileReference {
    switch source {
    case .file(let url):
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      return try await keep(draft(of: url))
    case .temporary(let url):
      // With the folder it was given for itself.
      defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
      return try await keep(draft(of: url))
    case .data(let data, let type, let name):
      return try await keep(draft(of: data, type: UTType(type) ?? .data, name: name))
    case .promised(let load):
      return try await read(load(), keep)
    }
  }

  private static func draft(of url: URL) throws -> AttachmentDraft {
    let name = url.lastPathComponent
    // Coordinated reading is what brings a file from iCloud Drive to this device.
    var fault: NSError?
    var found: Result<URLResourceValues, any Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &fault) { url in
      found = Result { try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .isDirectoryKey]) }
    }
    guard fault == nil, let values = try? found?.get() else { throw AttachmentRefusal.unreadable(name: name) }
    guard values.isDirectory != true else { throw AttachmentRefusal.folder(name: name) }
    guard let bytes = values.fileSize else { throw AttachmentRefusal.unreadable(name: name) }
    guard bytes <= limit else { throw AttachmentRefusal.tooLarge(name: name) }
    let type = values.contentType ?? UTType(filenameExtension: url.pathExtension) ?? .data
    let size = type.conforms(to: .image) ? CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(size(of:)) : nil
    return AttachmentDraft(content: .file(url), name: name, type: type.identifier, size: size)
  }

  private static func draft(of data: Data, type: UTType, name: String?) throws -> AttachmentDraft {
    let source = type.conforms(to: .image) || type == .data ? CGImageSourceCreateWithData(data as CFData, nil) : nil
    let size = source.flatMap(size(of:))
    // Whoever hands over a picture does not always know its format; the picture does.
    let found = size == nil ? type : source.flatMap(CGImageSourceGetType).flatMap { UTType($0 as String) } ?? type
    let full = title(name, isPicture: size != nil, type: found)
    guard data.count <= limit else { throw AttachmentRefusal.tooLarge(name: full) }
    return AttachmentDraft(content: .data(data), name: full, type: found.identifier, size: size)
  }

  private static func title(_ name: String?, isPicture: Bool, type: UTType) -> String {
    let given = name.flatMap { $0.isEmpty ? nil : $0 }
    let words = given ?? (isPicture ? String(localized: "Picture", table: "Blocks") : String(localized: "File", table: "Blocks"))
    let ending = type.preferredFilenameExtension ?? ""
    return ending.isEmpty || (words as NSString).pathExtension.lowercased() == ending.lowercased() ? words : "\(words).\(ending)"
  }

  /// As it is shown, so with the sides exchanged for a photo taken upright. Nil for what cannot be drawn.
  private static func size(of source: CGImageSource) -> AttachmentDraft.ImageSize? {
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
      width > 0, height > 0
    else { return nil }
    let isTurned = ((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) >= 5
    return isTurned ? AttachmentDraft.ImageSize(width: height, height: width) : AttachmentDraft.ImageSize(width: width, height: height)
  }
}
