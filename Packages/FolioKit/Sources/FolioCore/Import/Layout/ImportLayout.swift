import Foundation

/// Turns files and folders into pages in pages. What stands beside a folder of the same name is the page the folder's content belongs to; a table is a database and
/// the pages in its folder are rows; a folder that has no page is one itself.
struct ImportLayout {
  private struct Listing {
    var folders = [String]()
    var pages = [Int]()
    var tables = [Int]()
    /// Whether a page or table is somewhere inside, or nothing at all, so that the folder means something by itself.
    var isKept = false
  }

  let set: ImportSet
  let base: String
  let isNotion: Bool
  let record: ExportRecord?
  private let makeID: () -> PageID
  private var listings: [String: Listing] = [:]

  private(set) var nodes = [ImportNode]()
  /// Whose content each folder holds. Exports without ids in their folders' names mix what belongs to pages of one name.
  private(set) var owners: [String: [Int]] = [:]
  private var byItem: [Int: Int] = [:]

  init(_ set: ImportSet, isNotion: Bool, record: ExportRecord?, makeID: @escaping () -> PageID) {
    self.set = set
    self.isNotion = isNotion
    self.record = record
    self.makeID = makeID
    var folders: [String: Listing] = ["": Listing()]
    func keep(_ folder: String) {
      guard folders[folder] == nil else { return }
      let parent = ImportPath.folder(of: folder)
      keep(parent)
      folders[folder] = Listing()
      folders[parent]?.folders.append(folder)
    }
    func mark(_ folder: String) {
      var folder = folder
      while folders[folder]?.isKept == false {
        folders[folder]?.isKept = true
        folder = ImportPath.folder(of: folder)
      }
    }
    for (index, file) in set.files.enumerated() {
      keep(file.folder)
      if file.kind.isPage { folders[file.folder]?.pages.append(index) } else if file.kind == .table { folders[file.folder]?.tables.append(index) } else { continue }
      mark(file.folder)
    }
    for folder in set.emptyFolders where !isNotion {
      keep(folder)
      mark(folder)
    }
    // A folder around everything says no more than the name of the whole.
    var base = ""
    while let listing = folders[base], listing.folders.count == 1, listing.pages.isEmpty, listing.tables.isEmpty, !set.files.contains(where: { $0.folder == base }),
      !set.emptyFolders.contains(listing.folders[0])
    {
      base = listing.folders[0]
    }
    self.base = base
    listings = folders
    walk(base)
    if record != nil { placeByRecord() }
  }

  // From the folders.

  /// A folder whose own files have their nodes, with the folders in it that are still to be gone into.
  private struct OpenFolder {
    let path: String
    let holder: Int?
    let named: Directory
    var rest: ArraySlice<String>
  }

  /// Goes into every folder in the order of their paths, each with all that is in it before the next.
  private mutating func walk(_ base: String) {
    var stack = [open(base, holder: nil)]
    while var folder = stack.popLast() {
      guard let path = folder.rest.popFirst() else { continue }
      stack.append(folder)
      // A folder of nothing but files still says whose they are.
      if listings[path]?.isKept ?? false {
        stack.append(enter(path, in: folder))
      } else {
        owners[path] = folder.named[Name(folder: ImportPath.name(of: path), isNotion)]
      }
    }
  }

  private mutating func open(_ folder: String, holder: Int?, leavingOut note: Int? = nil) -> OpenFolder {
    let listing = listings[folder] ?? Listing()
    owners[folder] = holder.map { [$0] } ?? []
    var tables = [String: Int]()
    for file in listing.tables {
      let path = set.files[file].path
      let name = Name(set.files[file], isNotion)
      let item = record?.item(ofTable: path)
      let key = name.id ?? path
      let node = tables[key] ?? add(.database, name.title, in: folder, of: holder, item: item)
      tables[key] = node
      nodes[node].isRenamed = record?.isRenamed(path) ?? false
      if name.isWhole { nodes[node].tables.insert(file, at: 0) } else { nodes[node].tables.append(file) }
    }
    var databases = Directory()
    for node in tables.values.sorted() { if let file = nodes[node].tables.first { databases.add(node, Name(set.files[file], isNotion)) } }
    var named = databases
    for file in listing.pages where file != note {
      let name = Name(set.files[file], isNotion)
      let item = record?.item(ofPage: set.files[file].path)
      if let item, let known = byItem[item] {
        nodes[known].file = file
      } else if item == nil, let database = databases.byKey[name.key]?.first, nodes[database].file == nil {
        // The text of the database itself.
        nodes[database].file = file
      } else {
        let variant = item.flatMap { record?.items[$0].page.variant.known } ?? .page
        let node = add(variant == .folder ? .page : variant, name.title, in: folder, of: holder, item: item)
        nodes[node].file = file
        named.add(node, name)
      }
    }
    return OpenFolder(path: folder, holder: holder, named: named, rest: listing.folders[...])
  }

  private mutating func enter(_ path: String, in folder: OpenFolder) -> OpenFolder {
    let name = Name(folder: ImportPath.name(of: path), isNotion)
    if let item = record?.item(ofFolder: path) {
      let node = byItem[item] ?? add(record?.items[item].page.variant.known ?? .folder, name.title, in: folder.path, of: folder.holder, item: item)
      if nodes[node].variant == .folder { nodes[node].isRenamed = record?.isRenamed(path) ?? false }
      return open(path, holder: node)
    }
    if let found = folder.named[name] {
      // Rows are told by their names, so a database is asked before a page that may only link to them.
      let candidates = found.sorted { (nodes[$0].variant != .database ? 1 : 0, $0) < (nodes[$1].variant != .database ? 1 : 0, $1) }
      let opened = open(path, holder: candidates[0])
      owners[path] = candidates
      return opened
    }
    let note = isNotion ? nil : listings[path]?.pages.first { Name(set.files[$0], false).stem == name.stem }
    let isRow = folder.holder.map { nodes[$0].variant == .database } ?? false
    let node = add(note != nil || isRow ? .page : .folder, name.title, in: folder.path, of: folder.holder, item: nil)
    nodes[node].file = note
    return open(path, holder: node, leavingOut: note)
  }

  private mutating func add(_ variant: PageVariant, _ name: String, in folder: String, of holder: Int?, item: Int?) -> Int {
    nodes.append(ImportNode(id: makeID(), variant: variant, parent: holder, name: name, folder: folder, item: item))
    if let item { byItem[item] = nodes.count - 1 }
    return nodes.count - 1
  }

  /// The app's own record knows where each page was, also where names were changed to fit into a folder. What it does not know, or was put elsewhere since, stays where its
  /// file is.
  private mutating func placeByRecord() {
    guard let record else { return }
    let top = owners[record.base]?.first
    for (index, item) in record.items.enumerated() where byItem[index] == nil && item.page.variant == .folder && item.folder == nil {
      _ = add(.folder, item.page.title, in: record.base, of: top, item: index)
    }
    for index in nodes.indices {
      guard let item = nodes[index].item else { continue }
      if record.rehoused.contains(item) {
        if let file = nodes[index].tables.first ?? nodes[index].file { nodes[index].parent = owners[set.files[file].folder]?.first }
        continue
      }
      let parent = record.items[item].page.place.container.parent.flatMap { record.index[$0] }
      if let parent, let node = byItem[parent] { nodes[index].parent = node } else if parent == nil { nodes[index].parent = top }
    }
    nodes.breakLoops(top: top)
  }

  private struct Name {
    let title: String
    let stem: String
    let id: String?
    let isWhole: Bool

    init(_ file: ImportFile, _ isNotion: Bool) { self.init(stem: FileType.stem(of: file.name), isNotion) }

    init(folder: String, _ isNotion: Bool) { self.init(stem: folder, isNotion) }

    private init(stem: String, _ isNotion: Bool) {
      let name = isNotion ? NotionName(stem) : nil
      self.stem = TextFolding.caseFolded(stem)
      title = name?.title ?? stem
      id = name?.id
      isWhole = name?.isWhole ?? false
    }

    var key: String { id ?? stem }
  }

  /// The pages and tables of one folder by name, to find whose folder another one is.
  private struct Directory {
    private(set) var byKey: [String: [Int]] = [:]
    private var byTitle: [String: [Int]] = [:]

    mutating func add(_ node: Int, _ name: Name) {
      byKey[name.key, default: []].append(node)
      if name.id != nil { byTitle[TextFolding.caseFolded(name.title), default: []].append(node) }
    }

    /// Newer exports leave the id out of a folder's name.
    subscript(folder: Name) -> [Int]? { byKey[folder.key] ?? (folder.id == nil ? byTitle[folder.stem] : nil) }
  }
}
