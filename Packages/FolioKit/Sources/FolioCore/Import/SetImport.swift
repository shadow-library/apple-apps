import Foundation
import ShadowCore

/// One folder or archive on its way to pages: first its tables, which name the values of their rows, then its pages, then what they say about one another.
struct SetImport {
  let set: ImportSet
  let options: ImportOptions
  let moment: EditMoment
  let isNotion: Bool
  let record: ExportRecord?
  let recorded: RecordedPages?
  let index: LinkIndex
  let shelf: AttachmentShelf
  let anchors: ImportAnchors
  let scratch: ImportScratch
  /// What the folder around everything is called.
  let name: String
  let owners: [String: [Int]]

  var nodes: [ImportNode]
  var notes = ImportNotes()
  /// The node of each id.
  var places: [PageID: Int]
  /// Colors the app's own record has for its tags, by name.
  var tagColors: [String: FolioColor] = [:]
  /// The pages of a site the app wrote, in the order of its list of contents.
  var contents = [Int]()
  /// Pages the record names that are in the workspace and not in the import.
  var outside = RecordedPages.Outside()

  init(_ chosen: ImportSet, number: Int, options: ImportOptions, moment: EditMoment, scratch: ImportScratch, reader: inout ImportFileReader) throws {
    var set = chosen
    var notes = ImportNotes()
    isNotion = Self.isNotion(chosen)
    var record = Self.takeRecord(of: &set, &reader, &notes)
    if let known = record {
      let moved = try MovedFiles(set, known, zone: moment.zone, limits: options.limits.markup, &reader)
      record?.apply(moved)
      record?.markAttachments(in: &set)
    }
    if isNotion {
      // Its list of contents says nothing the folders do not.
      for file in set.files where file.name.lowercased() == "index.html" { notes.add(.skippedFile, file.path) }
      set.files.removeAll { $0.name.lowercased() == "index.html" }
    }
    for file in set.files where file.kind.isAttachment && file.bytes > options.limits.attachmentBytes { notes.add(.attachmentTooLarge, file.path) }

    let layout = ImportLayout(set, isNotion: isNotion, record: record) { moment.newID() }
    guard layout.nodes.count <= options.limits.pages else { throw FolioError.importTooLarge(layout.nodes.count, options.limits.pages, "pages") }
    shelf = AttachmentShelf(set.files, number: number, record: record, limit: options.limits.attachmentBytes, scratch: scratch, pictureName: options.words.picture)
    var index = LinkIndex(base: layout.base, isNotion: isNotion)
    for (node, page) in layout.nodes.enumerated() {
      for file in [page.file].compactMap(\.self) + page.tables {
        index.add(.node(node), at: set.files[file].path, isPage: true)
        if isNotion, let id = NotionName(FileType.stem(of: set.files[file].name)).id { index.add(node, id: id) }
      }
    }
    for (folder, holders) in layout.owners {
      guard let holder = holders.first else { continue }
      index.add(.node(holder), at: folder, isFolder: true)
      if isNotion, let id = NotionName(ImportPath.name(of: folder)).id { index.add(holder, id: id) }
    }
    let known = Set(layout.nodes.flatMap { [$0.file].compactMap(\.self) + $0.tables })
    var paths = [String: Int]()
    for (file, entry) in set.files.enumerated() {
      paths[entry.path] = file
      if !known.contains(file) { index.add(.file(file), at: entry.path) }
    }

    if let record {
      for (path, before) in record.before.sorted(by: { $0.key < $1.key }) { index.add(before, for: path) }
      let items = layout.nodes.compactMap { node in node.item.map { (record.items[$0].page.id, node.id) } }
      recorded = RecordedPages(record, nodes: Dictionary(items) { first, _ in first }, shelf: shelf, files: paths) { (moment.newID() as PageID).uuid }
      tagColors = Dictionary(record.tags.values.map { (TagName.folded($0.name), $0.color) }) { first, _ in first }
    } else {
      recorded = nil
    }
    self.set = set
    self.record = record
    self.options = options
    self.moment = moment
    self.scratch = scratch
    self.index = index
    self.notes = notes
    anchors = ImportAnchors { (moment.newID() as BlockID).uuid }
    name = layout.base.isEmpty ? chosen.name : ImportPath.name(of: layout.base)
    owners = layout.owners
    nodes = layout.nodes
    places = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
  }

  /// How many files there are to read.
  var steps: Int { nodes.reduce(0) { $0 + $1.tables.count + ($1.file == nil ? 0 : 1) } }

  /// `outside` are the pages in the workspace that the record names.
  mutating func run(_ reader: inout ImportFileReader, _ outside: RecordedPages.Outside, _ step: () -> Void) throws {
    self.outside = outside
    try readTables(&reader, step)
    try readPages(&reader, step)
    try adoptTables()
    settleOwners()
    try matchRows()
    showValues()
    applyRecord()
    try makeDatabases()
    dropDeadLinks()
    try collectFiles()
  }

  /// Names that end in an id are those of a Notion export. One such name among others can be anything.
  private static func isNotion(_ set: ImportSet) -> Bool {
    let files = set.files.filter { $0.kind.isPage || $0.kind == .table }
    return files.count { NotionName(FileType.stem(of: $0.name)).id != nil } * 2 > files.count - 1 && files.contains { NotionName(FileType.stem(of: $0.name)).id != nil }
  }

  private static func takeRecord(of set: inout ImportSet, _ reader: inout ImportFileReader, _ notes: inout ImportNotes) -> ExportRecord? {
    let found = set.files.filter { $0.kind == .sidecar }.sorted { (ImportPath.depth(of: $0.path), $0.path) < (ImportPath.depth(of: $1.path), $1.path) }
    set.files.removeAll { $0.kind == .sidecar }
    guard let file = found.first else { return nil }
    guard file.bytes <= ExportSidecar.maximumBytes, let data = try? reader.content(of: file), let sidecar = ExportSidecar(data) else {
      for other in found.dropFirst() { notes.add(.skippedFile, other.path) }
      notes.add(.recordUnreadable, file.path)
      return nil
    }
    let record = ExportRecord(sidecar, base: file.folder)
    for other in found.dropFirst() {
      // A page can keep the record of another export as an attachment.
      if let known = record.reference(of: other.path) {
        var other = other
        other.kind = .attachment(type: known.type)
        set.files.append(other)
      } else {
        notes.add(.skippedFile, other.path)
      }
    }
    return record
  }

  // Reading.

  private mutating func readTables(_ reader: inout ImportFileReader, _ step: () -> Void) throws {
    let limits = options.limits.markup
    for node in nodes.indices {
      for file in nodes[node].tables {
        defer { step() }
        guard let data = try content(of: set.files[file], &reader) else { continue }
        guard let read = parsed(set.files[file], { () throws(FolioError) in try CSVReader.read(data, limits: limits) }) else { continue }
        let table = ImportedTable(read, isExport: isNotion || nodes[node].item != nil, hasHeaderRow: options.hasHeaderRow, columnName: options.words.column)
        // The second table of a Notion database is what its view showed of the first.
        if nodes[node].table == nil { nodes[node].table = table } else { nodes[node].table?.shown = table.columns.map(\.name) }
      }
    }
  }

  private mutating func readPages(_ reader: inout ImportFileReader, _ step: () -> Void) throws {
    let moment = moment
    let pages = PageFileReader(
      isNotion: isNotion, isVault: set.isVault, isOwn: record != nil, zone: moment.zone, limits: options.limits.markup, makeID: { (moment.newID() as BlockID).uuid })
    let ids = nodes.map(\.id)
    for node in nodes.indices {
      guard let file = nodes[node].file.map({ set.files[$0] }) else { continue }
      defer { step() }
      nodes[node].isRead = false
      guard let data = try content(of: file, &reader) else { continue }
      let item = nodes[node].item.flatMap { record?.items[$0] }
      let isUnchanged = item?.digest.map { $0 == sha256Hex(data) } ?? false
      let before = record?.before[file.path].map(ImportPath.folder(of:))
      let folders = isUnchanged ? [before, file.folder] : [file.folder, before]
      func follower() -> LinkFollower { LinkFollower(index, pages: ids, shelf: shelf, anchors: anchors, folders: folders.compactMap(\.self), node: node) }
      let (columns, links) = (columns(of: node), follower())
      var found = ImportNotes()
      guard let page = parsed(file, { () throws(FolioError) in try pages.read(data, file, columns: columns, links, &found) }) else { continue }
      let own = Self.addresses(in: item?.blocks ?? [])
      links.noteMissing(of: file.path, in: &found) { Self.isLocal($0, in: folders.compactMap(\.self), record, isUnchanged: isUnchanged, own) }
      if page.isIndex {
        // Its links say in which order the outermost pages stand; the folders say the rest.
        notes.add(.skippedFile, file.path)
        contents = page.mentions
        continue
      }
      notes.add(found)
      nodes[node].content = page
      nodes[node].isRead = true
      nodes[node].content.isUnchanged = isUnchanged
      if !isUnchanged, let text = item?.text {
        var quiet = ImportNotes()
        nodes[node].content.told = try? pages.read(Data(text.utf8), file, columns: columns, follower(), &quiet).branches
      }
      if nodes[node].content.createdAt == nil { nodes[node].content.createdAt = file.createdAt }
      if nodes[node].content.editedAt == nil { nodes[node].content.editedAt = file.editedAt }
    }
  }

  /// The values of a page that is in no database stand in a table at its top, and their files below it.
  private mutating func showValues() {
    let moment = moment
    for node in nodes.indices where nodes[node].row == nil && nodes[node].item == nil && nodes[node].content.table == nil {
      let values = nodes[node].content.values.filter { !$0.cell.isEmpty }
      guard !values.isEmpty else { continue }
      nodes[node].content.table = PageFileReader.table(of: values.map { ($0.column.name, $0.cell.shown) }) { (moment.newID() as BlockID).uuid }
      nodes[node].content.branches.insert(contentsOf: blocks(showing: values.flatMap { $0.cell.rich?.files ?? [] }), at: 0)
    }
  }

  /// One file that cannot be read is said and does not stop the others.
  private mutating func content(of file: ImportFile, _ reader: inout ImportFileReader) throws -> Data? {
    try Task.checkCancellation()
    guard file.bytes <= options.limits.markup.bytes else {
      notes.add(.fileTooLarge, file.path)
      return nil
    }
    guard let data = try? reader.content(of: file) else {
      notes.add(.unreadableFile, file.path)
      return nil
    }
    return data
  }

  private mutating func parsed<Value>(_ file: ImportFile, _ read: () throws(FolioError) -> Value) -> Value? {
    do {
      return try read()
    } catch {
      notes.add(error.reason == .markupTooLarge ? .fileTooLarge : .unreadableFile, file.path)
      return nil
    }
  }

  /// The columns of the database a page may be a row of; nil for one that is in none.
  private func columns(of node: Int) -> [String]? {
    if let item = nodes[node].item, let record {
      guard case .database(let database) = record.items[item].page.place.container, let place = record.index[database] else { return nil }
      return record.items[place].database?.properties.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }.map(\.name)
    }
    let holders = [nodes[node].parent].compactMap(\.self) + (owners[nodes[node].folder] ?? [])
    let names = holders.filter { nodes[$0].variant == .database }.flatMap { nodes[$0].table?.columns.map(\.name) ?? [] }
    return names.isEmpty ? nil : names
  }

  // Asking.

  func title(of node: Int) -> String {
    let own = nodes[node].content.title ?? ""
    // The app's own record is exact, down to the spaces around a title.
    if nodes[node].item != nil, nodes[node].content.title != nil { return PageTitle.oneLine(own) }
    let title = PageTitle.oneLine(own.allSatisfy(\.isWhitespace) ? nodes[node].name : own).trimmingCharacters(in: .whitespaces)
    // What an export calls a page without a title.
    return isNotion && title.lowercased() == "untitled" ? "" : title
  }

  /// The file a node is known by in a warning.
  func path(of node: Int) -> String { (nodes[node].tables.first ?? nodes[node].file).map { set.files[$0].path } ?? title(of: node) }

  func isInside(_ node: Int, _ other: Int) -> Bool {
    var next: Int? = node
    while let current = next {
      if current == other { return true }
      next = nodes[current].parent
    }
    return false
  }

  mutating func add(_ node: ImportNode) throws -> Int {
    guard nodes.count < options.limits.pages else { throw FolioError.importTooLarge(nodes.count + 1, options.limits.pages, "pages") }
    nodes.append(node)
    places[node.id] = nodes.count - 1
    return nodes.count - 1
  }
}
