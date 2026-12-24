import Foundation
import ShadowCore
import ShadowSync

/// Where each page of an export stands: names made from the titles, in folders that mirror which page is inside which.
struct ExportPaths: Sendable {
  struct Place: Sendable {
    /// The page's own file.
    var file: String?
    /// A database's CSV file.
    var table: String?
    /// The folder of what is inside it.
    var folder: String?
  }

  enum Layout {
    case markdown
    case html
    case csv
  }

  static let attachments = "Attachments"
  static let index = "index.html"
  static let stylesheet = "style.css"

  /// What is inside a folder with a longer path stands beside it, since an archive and a disk hold paths of a limited length only.
  private static let longestFolder = 480
  /// Leaves room for a number and an extension in the 255 bytes a disk allows.
  private static let longestName = 240
  /// A title that ends as one of our files does would make a folder with the name of a file.
  private static let extensions: Set<String> = ["md", "csv", "html", "css", "json"]

  private(set) var places: [PageID: Place] = [:]
  /// Pages that do not stand in the folder of the page they are inside.
  private(set) var misplaced = [PageID]()
  /// The folders that stand for a page, for those with nothing in them.
  private(set) var folders = [String]()

  init(_ content: ExportContent, _ layout: Layout, _ words: ExportWords) {
    var names = ArchiveNames()
    _ = names.unique(Self.attachments)
    if layout == .html { _ = names.unique("index") }
    var folders = [PageID: String]()
    var flattened = Set<PageID>()
    for id in content.order {
      guard let page = content.pages[id] else { continue }
      if layout == .csv {
        guard page.variant == .database else { continue }
        places[id] = Place(table: names.unique(Self.stem(page.record.title, words), extension: "csv"))
        continue
      }
      guard !content.isPlainRow(id, layout == .markdown ? .markdown : .html) else { continue }
      let parent = content.isRoot(id) ? nil : page.record.place.container.parent
      let outer = parent.flatMap { folders[$0] } ?? ""
      if let parent, flattened.contains(parent) { misplaced.append(id) }
      let path = (outer.isEmpty ? "" : outer + "/") + names.unique(Self.stem(page.record.title, words), in: outer)
      let isShort = path.utf8.count <= Self.longestFolder
      folders[id] = isShort ? path : outer
      if !isShort { flattened.insert(id) }

      var place = Place()
      switch (layout, page.variant) {
      case (.markdown, .folder):
        place.folder = path
        self.folders.append(path)
      case (.markdown, .database):
        place.table = path + ".csv"
        if !page.blocks.isEmpty { place.file = path + ".md" }
      case (.markdown, .page): place.file = path + ".md"
      case (.html, _), (.csv, _): place.file = path + ".html"
      }
      places[id] = place
      if let parent, !flattened.contains(parent) { places[parent]?.folder = folders[parent] }
    }
  }

  subscript(page: PageID) -> Place? { places[page] }

  /// The way from the folder a file is in to another path of the export.
  static func relative(_ target: String, from file: String) -> String {
    // A name can begin with a combining accent, which makes one character of it and the sign before.
    let start = file.unicodeScalars.split(separator: "/").dropLast().map(String.init)
    let end = target.unicodeScalars.split(separator: "/").map(String.init)
    let shared = zip(start, end.dropLast()).prefix { $0 == $1 }.count
    return (Array(repeating: "..", count: start.count - shared) + end.dropFirst(shared)).joined(separator: "/")
  }

  /// The name for a page without an extension.
  static func stem(_ title: String, _ words: ExportWords) -> String {
    let name = ArchiveName.stem(words.title(title), fallback: words.untitled, bytes: longestName)
    guard let dot = name.lastIndex(of: "."), extensions.contains(name[name.index(after: dot)...].lowercased()) else { return name }
    return name[..<dot] + "-" + name[name.index(after: dot)...]
  }
}

/// The attachments an export needs, and the path of each that it holds.
struct ExportFiles: Sendable {
  /// Each once, in the order the pages name them.
  private(set) var wanted = [FileReference]()
  private(set) var paths: [BlobID: String] = [:]
  /// What an import takes a file for, by its path.
  private(set) var references: [String: FileReference] = [:]
  private(set) var missing = [MissingAttachment]()
  private var positions: [BlobID: Int] = [:]
  private var names = ArchiveNames()

  /// Named twice, a file takes the reference with a name: a picture used as an icon has none.
  mutating func want(_ file: FileReference) {
    guard let position = positions[file.blob] else {
      positions[file.blob] = wanted.count
      wanted.append(file)
      return
    }
    if wanted[position].name.isEmpty { wanted[position] = file }
  }

  /// How large the wanted ones are together. The sizes come from other devices and can be any number.
  var wantedBytes: Int {
    wanted.reduce(0) { sum, file in
      let (total, isTooLarge) = sum.addingReportingOverflow(max(file.bytes, 0))
      return isTooLarge ? .max : total
    }
  }

  mutating func want(icon: PageIcon?) { if case .image(let blob) = icon { want(FileReference(icon: blob)) } }

  mutating func add(_ file: FileReference, holding content: Data) -> String {
    let (stem, ending) = AttachmentName.parts(of: file, holding: content)
    let path = ExportPaths.attachments + "/" + names.unique(stem, extension: ending, fallback: "File", in: ExportPaths.attachments)
    paths[file.blob] = path
    references[path] = file
    return path
  }

  mutating func addMissing(_ file: FileReference) { missing.append(MissingAttachment(id: file.blob, name: file.name)) }
}

extension FileReference {
  /// A picture used as an icon, which is stored by its blob alone, as the markup writers ask for it.
  init(icon: BlobID) { self.init(blob: icon, name: "", type: "public.image", bytes: 0) }
}

/// The name an attachment gets on a disk, where its extension is what tells other programs what it is.
enum AttachmentName {
  private static let extensions = [
    "public.png": "png", "public.jpeg": "jpg", "public.heic": "heic", "public.tiff": "tiff", "com.compuserve.gif": "gif", "org.webmproject.webp": "webp",
    "public.svg-image": "svg", "com.adobe.pdf": "pdf", "public.plain-text": "txt", "public.html": "html", "public.comma-separated-values-text": "csv", "public.json": "json",
    "public.mpeg-4": "mp4", "com.apple.quicktime-movie": "mov", "public.mp3": "mp3", "com.apple.m4a-audio": "m4a", "public.zip-archive": "zip",
  ]

  static func parts(of file: FileReference, holding content: Data) -> (stem: String, extension: String) {
    if let dot = file.name.lastIndex(of: "."), dot > file.name.startIndex {
      let ending = file.name[file.name.index(after: dot)...]
      if (1...12).contains(ending.utf8.count), ending.utf8.allSatisfy(MarkupByte.isAlphanumeric) { return (String(file.name[..<dot]), String(ending)) }
    }
    return (file.name, extensions[file.type] ?? sniffed(content))
  }

  /// The kinds of picture an icon or a pasted image without a name can be.
  private static func sniffed(_ content: Data) -> String {
    let head = Array(content.prefix(16))
    if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
    if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
    if head.starts(with: "GIF8".utf8) { return "gif" }
    if head.starts(with: "RIFF".utf8), head.dropFirst(8).starts(with: "WEBP".utf8) { return "webp" }
    if head.dropFirst(4).starts(with: "ftyphei".utf8) || head.dropFirst(4).starts(with: "ftypmif1".utf8) { return "heic" }
    if head.dropFirst(4).starts(with: "ftypavif".utf8) { return "avif" }
    if head.starts(with: "%PDF".utf8) { return "pdf" }
    return ""
  }
}
