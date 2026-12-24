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
  let files: [String: FileReference]
  /// Where the file of an attachment is.
  let places: [BlobID: String]
  private let pages: [String: Int]
  private let tables: [String: Int]
  private let folders: [String: Int]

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

  func item(ofPage path: String) -> Int? { pages[path] }
  func item(ofTable path: String) -> Int? { tables[path] }
  func item(ofFolder path: String) -> Int? { folders[path] }

  /// Whether an address in a file of the export leads to another one, there or not. Any other relative address was one before the export.
  func names(_ address: String, from folder: String) -> Bool {
    guard let path = MarkupAddress.relative(address)?.path, let found = ImportPath.resolved(ImportPath.composed(path), from: folder) else { return false }
    return pages[found] != nil || tables[found] != nil || folders[found] != nil || files[found] != nil
  }
}
