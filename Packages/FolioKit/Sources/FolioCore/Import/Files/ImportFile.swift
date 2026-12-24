import Foundation
import ShadowCore
import Synchronization

/// One file to import, known by its path from the root of what was chosen: composed letters, `/` between folders, never a way out.
struct ImportFile: Hashable, Sendable {
  enum Source: Hashable, Sendable {
    case disk(URL)
    /// An entry of one of the plan's archives.
    case entry(archive: Int, name: String)
  }

  let path: String
  let source: Source
  let bytes: Int
  var kind: FileKind
  /// In milliseconds, where the disk knows them.
  var createdAt: Int64?
  var editedAt: Int64?

  var name: String { ImportPath.name(of: path) }
  var folder: String { ImportPath.folder(of: path) }
}

/// Paths are taken apart by their bytes: a name can begin with a combining accent, which would make one character of it and the sign before.
enum ImportPath {
  private static let sign = UInt8(ascii: "/")

  static func name(of path: String) -> String { path.utf8.lastIndex(of: sign).map { String(path[path.utf8.index(after: $0)...]) } ?? path }

  /// The folder a path is in; the root is "".
  static func folder(of path: String) -> String { path.utf8.lastIndex(of: sign).map { String(path[..<$0]) } ?? "" }

  static func joined(_ folder: String, _ name: String) -> String { folder.isEmpty ? name : folder + "/" + name }

  static func depth(of path: String) -> Int { path.utf8.count { $0 == sign } }

  static func parts(of path: String) -> [String] { path.utf8.split(separator: sign).map { String(Substring($0)) } }

  static func isAbsolute(_ path: String) -> Bool { path.utf8.first == sign }

  static func isFolder(_ path: String) -> Bool { path.utf8.last == sign }

  /// A relative path followed from a folder; nil when it leads out of the root.
  static func resolved(_ path: String, from folder: String) -> String? {
    var parts = isAbsolute(path) || folder.isEmpty ? [] : self.parts(of: folder)
    for part in self.parts(of: path) where part != "." {
      if part == ".." {
        guard parts.popLast() != nil else { return nil }
      } else {
        parts.append(part)
      }
    }
    return parts.joined(separator: "/")
  }

  /// Names in links and in archives differ in how they compose accents.
  static func composed(_ path: String) -> String { path.utf8.allSatisfy { $0 < 0x80 } ? path : path.precomposedStringWithCanonicalMapping }

  /// The order a file list shows names in: numbers by their value, letter case aside.
  static func precedes(_ first: String, _ second: String) -> Bool {
    let order = first.compare(second, options: [.numeric, .caseInsensitive])
    return order == .orderedSame ? first < second : order == .orderedAscending
  }
}

/// A folder of its own for what a plan has to unpack, gone when the plan is.
final class ImportScratch: Sendable {
  static let prefix = "folio-import-"
  /// The folders in use by this process.
  private static let used = Mutex<Set<String>>([])

  private let directory: URL
  private let count = Mutex(0)

  init(_ moment: EditMoment) {
    let id: PageID = moment.newID()
    directory = FileManager.default.temporaryDirectory.appending(path: "\(Self.prefix)\(moment.device)-\(id)", directoryHint: .isDirectory)
    Self.used.withLock { _ = $0.insert(directory.lastPathComponent) }
  }

  deinit {
    try? FileManager.default.removeItem(at: directory)
    Self.used.withLock { _ = $0.remove(directory.lastPathComponent) }
  }

  func keep(_ data: Data) throws -> URL {
    let number = count.withLock { count in
      count += 1
      return count
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appending(path: String(number), directoryHint: .notDirectory)
    try data.write(to: url)
    return url
  }

  /// Removes what a process that ended in the middle left. One that was written to within the hour may be another process's.
  static func removeLeftovers(before now: Date) {
    let folder = FileManager.default.temporaryDirectory
    for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
      let name = url.lastPathComponent
      guard name.hasPrefix(prefix), !used.withLock({ $0.contains(name) }), let edited = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
        now.timeIntervalSince(edited) > 3_600
      else { continue }
      try? FileManager.default.removeItem(at: url)
    }
  }
}

/// Reads files where they are, each archive opened once.
struct ImportFileReader {
  let archives: [URL]
  private var opened: [Int: ZipArchive] = [:]

  init(_ archives: [URL], opened: [Int: ZipArchive] = [:]) {
    self.archives = archives
    self.opened = opened
  }

  mutating func content(of file: ImportFile) throws -> Data {
    switch file.source {
    case .disk(let url): return try Data(contentsOf: url, options: .mappedIfSafe)
    case .entry(let index, let name):
      guard let archive = archive(index), let entry = archive.entries[name] else { throw CocoaError(.fileReadNoSuchFile) }
      return try archive.contents(of: entry, maximumBytes: file.bytes)
    }
  }

  /// Nil for one that is gone or was replaced by something else.
  private mutating func archive(_ index: Int) -> ZipArchive? {
    if let archive = opened[index] { return archive }
    let archive = try? ZipArchive(contentsOf: archives[index], maximumBytes: .max, maximumEntries: .max)
    opened[index] = archive
    return archive
  }
}
