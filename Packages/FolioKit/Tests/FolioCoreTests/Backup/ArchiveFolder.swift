import Foundation
import ShadowCore

@testable import FolioCore

/// A folder of its own for the files a test writes, gone when the test is.
final class ArchiveFolder: Sendable {
  let url: URL

  init() throws {
    url = FileManager.default.temporaryDirectory.appending(path: "folio-archives-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  func file(_ name: String) -> URL { url.appending(path: name, directoryHint: .notDirectory) }
  var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))) ?? []).sorted() }

  func write(_ name: String, _ body: (inout ZipWriter) throws -> Void) throws -> URL {
    let file = file(name)
    var writer = try ZipWriter(creating: file)
    try body(&writer)
    _ = try writer.finish()
    return file
  }

  /// The archive with some entries changed, dropped where the change gives nil, or added.
  func rewrite(_ archive: URL, as name: String, _ change: (String, Data) throws -> Data?, adding extra: [String: Data] = [:], in folder: String = "") throws -> URL {
    let zip = try ZipArchive(contentsOf: archive, maximumBytes: .max, maximumEntries: .max)
    return try write(name) { writer in
      for entry in zip.entries.values.sorted(by: { $0.name < $1.name }) {
        if let content = try change(entry.name, try zip.contents(of: entry, maximumBytes: .max)) { try writer.add(content, as: folder + entry.name) }
      }
      for (name, content) in extra.sorted(by: { $0.key < $1.key }) { try writer.add(content, as: name) }
    }
  }

  func rewritingManifest(_ archive: URL, as name: String, _ change: (inout [String: JSONValue]) -> Void) throws -> URL {
    try rewrite(archive, as: name) { entry, content in
      guard entry == ArchiveManifest.fileName, var members = try CanonicalJSON.decode(content, mode: .lenient).objectValue else { return content }
      change(&members)
      return CanonicalJSON.encode(.object(members))
    }
  }
}
