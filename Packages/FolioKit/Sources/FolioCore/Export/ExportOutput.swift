import Foundation

/// The file an export is written to: under a hidden name in the folder it is meant for until it is whole, so that a stop at any moment leaves nothing that looks like one.
struct ExportOutput: Sendable {
  private let folder: URL
  private let partial: URL
  private var zip: ZipWriter?
  private var bytes = 0

  /// The marker keeps two exports into one folder out of each other's way.
  init(in folder: URL, marker: String, isArchive: Bool) throws(FolioError) {
    self.folder = folder
    partial = folder.appending(path: ArchiveBuilder.partialPrefix + marker, directoryHint: .notDirectory)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    } catch {
      throw .file(error)
    }
    if isArchive { zip = try ZipWriter(creating: partial) }
  }

  /// Without an archive the one entry is the whole file, whatever its path.
  mutating func add(_ data: Data, as path: String, modified: ZipTime = .none) throws(FolioError) {
    guard zip == nil else {
      try zip?.add(data, as: path, modified: modified)
      return
    }
    do {
      try data.write(to: partial)
    } catch {
      throw .file(error)
    }
    bytes = data.count
  }

  /// Gives the file its name, or the next free one like it: an export never replaces a file.
  mutating func finish(_ title: String, extension suffix: String, fallback: String) throws(FolioError) -> (url: URL, bytes: Int) {
    if zip != nil { bytes = try zip?.finish() ?? 0 }
    var names = ArchiveNames()
    while true {
      let url = folder.appending(path: names.unique(title, extension: suffix, fallback: fallback), directoryHint: .notDirectory)
      if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { continue }
      do {
        try FileManager.default.moveItem(at: partial, to: url)
        return (url, bytes)
      } catch {
        // Another export can have taken the name since it was looked at.
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { continue }
        throw .file(error)
      }
    }
  }

  func discard() { try? FileManager.default.removeItem(at: partial) }
}
