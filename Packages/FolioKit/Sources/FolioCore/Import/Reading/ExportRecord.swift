import ShadowSync

/// The app's own record beside an export, looked up by the paths of the files that are there. Its paths are never followed, only compared.
struct ExportRecord: Sendable {
  /// The folder the record lies in, which its paths start from.
  let base: String
  let items: [ExportSidecar.Item]
  let index: [PageID: Int]
  /// The rows of each database.
  let rows: [PageID: [Int]]
  let tags: [TagID: TagRecord]
  private(set) var files: [String: FileReference]
  /// Where the file of an attachment is.
  private(set) var places: [BlobID: String]
  private var pages: [String: Int]
  private var tables: [String: Int]
  private var folders: [String: Int]
  /// Where each file and folder that was renamed or moved since the export was before, by the path it has now.
  private(set) var before: [String: String] = [:]
  /// Pages that were put into another folder, so that they are not in the page the record has them in any more.
  private(set) var rehoused = Set<Int>()

  init(_ sidecar: ExportSidecar, base: String) {
    let items = sidecar.items
    func path(_ path: String) -> String { ImportPath.joined(base, ImportPath.composed(path)) }
    func lookup(_ member: (ExportSidecar.Item) -> String?) -> [String: Int] {
      Dictionary(items.enumerated().compactMap { index, item in member(item).map { (path($0), index) } }) { first, _ in first }
    }
    self.base = base
    self.items = items
    let index = Dictionary(items.enumerated().map { ($1.page.id, $0) }) { first, _ in first }
    self.index = index
    rows = items.indices.reduce(into: [:]) { rows, item in
      if case .database(let database) = items[item].page.place.container, index[items[item].page.id] == item { rows[database, default: []].append(item) }
    }
    tags = Dictionary(sidecar.tags.map { ($0.id, $0) }) { first, _ in first }
    files = Dictionary(sidecar.files.map { (path($0), $1) }) { first, _ in first }
    places = Dictionary(sidecar.files.map { ($1.blob, path($0)) }) { min($0, $1) }
    pages = lookup(\.path)
    tables = lookup(\.table)
    folders = lookup(\.folder)
  }

  /// Takes the files that were found under other paths for the ones they were.
  mutating func apply(_ moved: MovedFiles) {
    for (path, item) in moved.pages { pages[path] = item }
    for (path, item) in moved.tables { tables[path] = item }
    for (path, item) in moved.folders { folders[path] = item }
    for (path, old) in moved.attachments {
      guard let file = files[old] else { continue }
      files[path] = file
      places[file.blob] = path
    }
    before = moved.before
    rehoused = moved.rehoused
  }

  func reference(of path: String) -> FileReference? { files[path] }

  /// A text or a table a page keeps as an attachment is no page of its own.
  func markAttachments(in set: inout ImportSet) {
    for (index, file) in set.files.enumerated() where file.kind.isPage || file.kind == .table {
      if let known = files[file.path], pages[file.path] == nil, tables[file.path] == nil { set.files[index].kind = .attachment(type: known.type) }
    }
  }

  /// The full path of what the record says of an item.
  func path(_ path: String?) -> String? { path.map { ImportPath.joined(base, ImportPath.composed($0)) } }

  func item(ofPage path: String) -> Int? { pages[path] }
  func item(ofTable path: String) -> Int? { tables[path] }
  func item(ofFolder path: String) -> Int? { folders[path] }

  /// Whether a file or folder has another name than it was written under, wherever it is.
  func isRenamed(_ path: String) -> Bool { before[path].map { ImportPath.name(of: $0) != ImportPath.name(of: path) } ?? false }

  /// Whether an address in a file of the export leads to another one, there or not. Any other relative address was one before the export.
  func names(_ address: String, from folder: String) -> Bool {
    guard let path = MarkupAddress.relative(address)?.path, let found = ImportPath.resolved(ImportPath.composed(path), from: folder) else { return false }
    return pages[found] != nil || tables[found] != nil || folders[found] != nil || files[found] != nil
  }
}
