import Foundation
import ShadowCore

/// The files of one folder or archive that was chosen, or of all single files together.
struct ImportSet: Sendable {
  /// What the folder or archive is called; empty for single files.
  var name = ""
  var files = [ImportFile]()
  /// Folders without anything in them.
  var emptyFolders = [String]()
  /// The settings of an app whose notes break their lines where they mean to.
  var isVault = false
}

/// Lists what there is to import. Nothing is followed out of what was chosen: not a link, not a path with `..`, not an address on the web.
struct FileCollector {
  private static let systemFolder = "__MACOSX"
  private static let noise: Set<String> = [".DS_Store", systemFolder, "Thumbs.db", "desktop.ini", "Icon\r"]
  /// A nameless file larger than this is not looked into.
  private static let peekedBytes = 32 << 20

  let limits: ImportLimits
  let scratch: ImportScratch
  private(set) var archives = [URL]()
  private(set) var opened: [Int: ZipArchive] = [:]
  private(set) var notes = ImportNotes()
  private var fileCount = 0
  private var byteCount = 0
  private var textCount = 0

  init(_ limits: ImportLimits, _ scratch: ImportScratch) {
    self.limits = limits
    self.scratch = scratch
  }

  mutating func collect(_ urls: [URL]) throws -> [ImportSet] {
    var sets = [ImportSet]()
    var loose = ImportSet()
    var parts = [String: Int]()
    var taken = Set<String>()
    for url in urls {
      try Task.checkCancellation()
      let url = url.resolvingSymlinksInPath()
      let name = ImportPath.composed(url.lastPathComponent)
      let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey])
      if values?.isDirectory == true {
        var set = ImportSet(name: name)
        try list(url, into: &set)
        try unpackNested(&set)
        sets.append(set)
      } else if values?.isRegularFile == true, Self.isArchive(url, name) {
        do {
          var set = ImportSet(name: FileType.stem(of: name))
          try open(url, at: "", into: &set)
          try unpackNested(&set)
          // An export split into parts is one export.
          if let whole = Self.partName(set.name) {
            set.name = whole
            if let index = parts[whole] {
              sets[index].merge(set)
              continue
            }
            parts[whole] = sets.count
          }
          sets.append(set)
        } catch let error as ZipArchiveError {
          guard urls.count > 1 else { throw FolioError.opening(error) }
          notes.add(.unreadableFile, name)
        }
      } else if values?.isRegularFile == true {
        if Self.noise.contains(name) { continue }
        try add(url, path: Self.free(name, &taken), bytes: values?.fileSize ?? 0, to: &loose)
      } else {
        guard urls.count > 1 else { throw FolioError(.importUnreadable, "The file cannot be opened.") }
        notes.add(.unreadableFile, name)
      }
    }
    if !loose.files.isEmpty { sets.append(loose) }
    return sets.map { $0.sorted() }
  }

  /// An archive by its first bytes, unless its name says that it is a document that is only packed like one.
  static func isArchive(_ url: URL, _ name: String) -> Bool {
    let suffix = FileType.suffix(of: name)
    guard suffix == "zip" || suffix.isEmpty || suffix == BundleArchive.fileExtension || suffix == BackupExporter.fileExtension else { return false }
    if suffix == "zip" { return true }
    guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? handle.close() }
    return FileType.identifier(ofContent: (try? handle.read(upToCount: 16)) ?? Data()) == "public.zip-archive"
  }

  /// Files from different places may have one name.
  private static func free(_ name: String, _ taken: inout Set<String>) -> String {
    guard !taken.insert(name).inserted else { return name }
    let suffix = FileType.suffix(of: name)
    var number = 2
    while true {
      let next = "\(FileType.stem(of: name)) \(number)" + (suffix.isEmpty ? "" : "." + suffix)
      if taken.insert(next).inserted { return next }
      number += 1
    }
  }

  /// `Export-1234` for `Export-1234-Part-2`.
  private static func partName(_ name: String) -> String? {
    guard let range = name.range(of: "-Part-", options: .backwards), !name[range.upperBound...].isEmpty, name[range.upperBound...].utf8.allSatisfy(MarkupByte.isDigit) else {
      return nil
    }
    return String(name[..<range.lowerBound])
  }

  private mutating func list(_ root: URL, into set: inout ImportSet) throws {
    let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
    var stack = [(url: root, path: "")]
    while let folder = stack.popLast() {
      try Task.checkCancellation()
      guard let children = try? FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: keys) else {
        notes.add(.unreadableFile, folder.path)
        continue
      }
      var isEmpty = true
      for child in children {
        let name = ImportPath.composed(child.lastPathComponent)
        let path = ImportPath.joined(folder.path, name)
        guard keeps(name, path, &set) else { continue }
        isEmpty = false
        let values = try? child.resourceValues(forKeys: Set(keys))
        if values?.isSymbolicLink == true {
          notes.add(.unsafePath, path)
        } else if values?.isDirectory == true {
          if ImportPath.depth(of: path) + 1 > ImportLimits.depth { notes.add(.tooDeep, path) } else { stack.append((child, path)) }
        } else if values?.isRegularFile == true {
          try add(child, path: path, bytes: values?.fileSize ?? 0, values, to: &set)
        } else {
          notes.add(.unreadableFile, path)
        }
      }
      if isEmpty, !folder.path.isEmpty { set.emptyFolders.append(folder.path) }
    }
  }

  private mutating func open(_ url: URL, at root: String, into set: inout ImportSet) throws {
    let archive = try ZipArchive(contentsOf: url, maximumBytes: .max, maximumEntries: limits.files)
    let index = archives.count
    archives.append(url)
    opened[index] = archive
    let names = archive.entries.keys
    // Some old programs for Windows write their own sign between folders.
    let isWindows = names.contains { $0.contains("\\") } && !names.contains { ImportPath.depth(of: $0) > 0 }
    var folders = Set<String>()
    var filled = Set<String>()
    for entry in archive.entries.values.sorted(by: { $0.name < $1.name }) {
      try Task.checkCancellation()
      let name = isWindows ? entry.name.replacing("\\", with: "/") : entry.name
      guard ArchiveName.isSafePath(name), !entry.isSymbolicLink else {
        notes.add(.unsafePath, name)
        continue
      }
      let isFolder = ImportPath.isFolder(name)
      let path = ImportPath.joined(root, ImportPath.composed(isFolder ? String(name.unicodeScalars.dropLast()) : name))
      guard keeps(path, path, &set) else { continue }
      if ImportPath.depth(of: path) > ImportLimits.depth {
        notes.add(.tooDeep, path)
        continue
      }
      var folder = ImportPath.folder(of: path)
      while !folder.isEmpty, filled.insert(folder).inserted { folder = ImportPath.folder(of: folder) }
      if isFolder { folders.insert(path) } else { try add(archive, entry, index, path: path, to: &set) }
    }
    set.emptyFolders += folders.subtracting(filled).sorted()
  }

  /// Whether a path is one the owner sees. What only the system puts there is passed over without a word.
  private mutating func keeps(_ names: String, _ path: String, _ set: inout ImportSet) -> Bool {
    let parts = ImportPath.parts(of: names)
    func isNoise(_ index: Int) -> Bool { index == parts.count - 1 ? Self.noise.contains(parts[index]) : parts[index] == Self.systemFolder }
    guard let hidden = parts.indices.first(where: { parts[$0].hasPrefix(".") || isNoise($0) }) else { return true }
    if isNoise(hidden) || parts[hidden].hasPrefix("._") { return false }
    if parts[hidden] == ".obsidian" { set.isVault = true }
    notes.add(.hiddenFile, names == path ? parts[...hidden].joined(separator: "/") : path)
    return false
  }

  private mutating func add(_ url: URL, path: String, bytes: Int, _ values: URLResourceValues? = nil, to set: inout ImportSet) throws {
    let values = values ?? (try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey]))
    let kind = FileKind(name: ImportPath.name(of: path)) ?? (bytes <= Self.peekedBytes ? (try? Data(contentsOf: url, options: .mappedIfSafe)).map(FileKind.init(content:)) : nil)
    let edited = values?.contentModificationDate.map(Self.millis)
    try add(
      ImportFile(
        path: path, source: .disk(url), bytes: bytes, kind: kind ?? .attachment(type: FileType.data),
        createdAt: values?.creationDate.map(Self.millis).map { min($0, edited ?? $0) },
        editedAt: edited), to: &set)
  }

  private mutating func add(_ archive: ZipArchive, _ entry: ZipArchive.Entry, _ index: Int, path: String, to set: inout ImportSet) throws {
    var kind = FileKind(name: ImportPath.name(of: path))
    if kind == nil, entry.size <= Self.peekedBytes { kind = (try? archive.contents(of: entry, maximumBytes: Self.peekedBytes)).map(FileKind.init(content:)) }
    try add(
      ImportFile(path: path, source: .entry(archive: index, name: entry.name), bytes: entry.size, kind: kind ?? .attachment(type: FileType.data)), to: &set)
  }

  private mutating func add(_ file: ImportFile, to set: inout ImportSet) throws {
    fileCount += 1
    guard fileCount <= limits.files else { throw FolioError.importTooLarge(fileCount, limits.files, "files") }
    if file.kind.isAttachment {
      if file.bytes <= limits.attachmentBytes { byteCount += file.bytes }
    } else if file.kind != .support {
      if file.bytes <= limits.markup.bytes || file.kind == .sidecar {
        byteCount += file.bytes
        if file.kind != .sidecar { textCount += file.bytes }
      }
    }
    guard byteCount <= limits.bytes else { throw FolioError.importTooLarge(byteCount, limits.bytes, "bytes") }
    guard textCount <= limits.textBytes else { throw FolioError.importTooLarge(textCount, limits.textBytes, "bytes of text") }
    set.files.append(file)
  }

  /// A large export is an archive that holds nothing but archives. They are opened once; one inside those is a file like any other.
  private mutating func unpackNested(_ set: inout ImportSet) throws {
    guard !set.files.isEmpty, set.files.allSatisfy({ $0.kind == .archive }) else { return }
    let nested = set.files
    set.files = []
    let bytes = nested.reduce(0) { $0 + ($1.bytes <= limits.nestedArchiveBytes ? $1.bytes : 0) }
    guard bytes <= limits.bytes else { throw FolioError.importTooLarge(bytes, limits.bytes, "bytes") }
    let isOneExport = nested.count == 1 || nested.allSatisfy { Self.partName(FileType.stem(of: $0.name)) != nil }
    for file in nested.sorted(by: { ImportPath.precedes($0.path, $1.path) }) {
      try Task.checkCancellation()
      guard file.bytes <= limits.nestedArchiveBytes else {
        notes.add(.fileTooLarge, file.path)
        continue
      }
      let stem = FileType.stem(of: file.name)
      do {
        let url: URL
        switch file.source {
        case .disk(let place): url = place
        case .entry(let index, let name):
          guard let archive = opened[index], let entry = archive.entries[name] else { continue }
          url = try scratch.keep(try archive.contents(of: entry, maximumBytes: limits.nestedArchiveBytes))
        }
        var part = ImportSet()
        try open(url, at: isOneExport ? "" : stem, into: &part)
        set.merge(part)
      } catch is ZipArchiveError {
        notes.add(.unreadableFile, file.path)
      }
    }
    if nested.count == 1, set.name.isEmpty { set.name = FileType.stem(of: nested[0].name) }
  }

  private static func millis(_ date: Date) -> Int64 { Int64((min(max(date.timeIntervalSince1970, -1e11), 1e11) * 1000).rounded(.down)) }
}

extension ImportSet {
  /// The parts of a split export repeat some files.
  fileprivate mutating func merge(_ other: ImportSet) {
    let known = Dictionary(files.map { ($0.path, $0.bytes) }) { first, _ in first }
    files += other.files.filter { known[$0.path] != $0.bytes }
    let filled = Set(files.map(\.folder))
    emptyFolders = Set(emptyFolders + other.emptyFolders).filter { !filled.contains($0) }.sorted()
    isVault = isVault || other.isVault
  }

  fileprivate func sorted() -> ImportSet {
    var set = self
    set.files.sort { ImportPath.precedes($0.path, $1.path) }
    return set
  }
}
