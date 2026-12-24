import Foundation

/// Finds the files of an export of the app that have another name or place than its record says: by what is in them, by the folder around them, and by their title and time.
struct MovedFiles {
  /// The item of the record by the path its file has now.
  private(set) var pages: [String: Int] = [:]
  private(set) var tables: [String: Int] = [:]
  private(set) var folders: [String: Int] = [:]
  /// The path an attachment had by the one it has now.
  private(set) var attachments: [String: String] = [:]
  /// The path each file and folder had by the one it has now.
  private(set) var before: [String: String] = [:]
  /// Pages that were put into another folder, not only into one of another name.
  private(set) var rehoused = Set<Int>()

  private let record: ExportRecord
  /// Every folder there is.
  private var current = Set<String>()
  /// Folders by the name they had.
  private var renamed: [String: String] = [:]
  private var lostPages = [Int]()
  private var lostTables = [Int]()

  /// What an unknown page file says of itself.
  private struct Head {
    let title: String
    let created: Int64?
  }

  init(_ set: ImportSet, _ record: ExportRecord, zone: TimeZone, limits: MarkupLimits, _ reader: inout ImportFileReader) throws {
    self.record = record
    let paths = Set(set.files.map(\.path))
    func lost(_ member: (ExportSidecar.Item) -> String?) -> [Int] {
      record.items.indices.filter { record.index[record.items[$0].page.id] == $0 && record.path(member(record.items[$0])).map { !paths.contains($0) } ?? false }
    }
    lostPages = lost(\.path)
    lostTables = lost(\.table)
    let lostFiles = record.files.keys.filter { !paths.contains($0) }
    for folder in set.files.map(\.folder) + set.emptyFolders { keep(folder) }
    let lostFolders = record.items.indices.filter { index in record.path(record.items[index].folder).map { !current.contains($0) } ?? false }
    let new = set.files.filter { record.item(ofPage: $0.path) == nil && record.item(ofTable: $0.path) == nil && record.files[$0.path] == nil }
    guard !new.isEmpty || !lostFolders.isEmpty, !lostPages.isEmpty || !lostTables.isEmpty || !lostFiles.isEmpty || !lostFolders.isEmpty else { return }

    var heads = [String: Head]()
    try findPages(new.filter { $0.kind == .markdown }, zone, limits, &heads, &reader)
    matchFolders()
    follow(new)
    findPages(by: heads)
    try findTables(new.filter { $0.kind == .table && tables[$0.path] == nil }, limits, &reader)
    matchFolders()
    follow(new)
    for (now, old) in renamed { if let item = record.item(ofFolder: old) { folders[now] = item } }
    matchEmpty(set.emptyFolders, lostFolders)
    let (pages, tables) = (pages, tables)
    findAttachments(new.filter { pages[$0.path] == nil && tables[$0.path] == nil }, lostFiles)
    for (now, item) in pages { before[now] = record.path(record.items[item].path) }
    for (now, item) in tables { before[now] = record.path(record.items[item].table) }
    for (now, item) in folders { before[now] = record.path(record.items[item].folder) }
    for (now, old) in attachments { before[now] = old }
    noteRehoused()
  }

  private mutating func keep(_ folder: String) {
    var folder = folder
    while !folder.isEmpty, current.insert(folder).inserted { folder = ImportPath.folder(of: folder) }
  }

  // Pages.

  /// A file that was only renamed says word for word what it did.
  private mutating func findPages(_ new: [ImportFile], _ zone: TimeZone, _ limits: MarkupLimits, _ heads: inout [String: Head], _ reader: inout ImportFileReader) throws {
    guard !lostPages.isEmpty else { return }
    var byDigest = [String: [Int]]()
    for item in lostPages { if let digest = record.items[item].digest { byDigest[digest, default: []].append(item) } }
    for file in new where file.bytes <= limits.bytes {
      try Task.checkCancellation()
      guard let data = try? reader.content(of: file) else { continue }
      let digest = sha256Hex(data)
      if var same = byDigest[digest], !same.isEmpty {
        let place = same.firstIndex { record.path(record.items[$0].path).map(ImportPath.name(of:)) == file.name } ?? 0
        take(same.remove(at: place), for: file.path)
        byDigest[digest] = same
        continue
      }
      var options = MarkdownReader.Options()
      options.takesTitle = true
      options.limits = limits
      guard let text = try? MarkupText.decode(data), let document = try? MarkdownReader.read(text, options: options) else { continue }
      heads[file.path] = Head(title: RowMatcher.exact(document.title ?? ""), created: document.frontMatter["created"].flatMap { PageHead.instant($0.text, zone) })
    }
  }

  private mutating func take(_ item: Int, for path: String) {
    pages[path] = item
    lostPages.removeAll { $0 == item }
  }

  /// One that was changed as well still has its title or the time it was made, if no other has the same.
  private mutating func findPages(by heads: [String: Head]) {
    let record = record
    func minute(_ millis: Int64) -> Int64 { millis / 60_000 }
    func title(_ item: Int) -> String { RowMatcher.exact(record.items[item].page.title) }
    func created(_ item: Int) -> Int64 { minute(record.items[item].page.createdAt) }
    let tests: [(Head, Int) -> Bool] = [
      { head, item in !head.title.isEmpty && head.title == title(item) && head.created.map(minute) == created(item) },
      { head, item in !head.title.isEmpty && head.title == title(item) }, { head, item in head.created.map(minute) == created(item) },
    ]
    for test in tests {
      let open = heads.filter { pages[$0.key] == nil }.sorted { ImportPath.precedes($0.key, $1.key) }
      let found = open.compactMap { path, head -> (String, Int)? in
        let items = lostPages.filter { test(head, $0) }
        return items.count == 1 && open.count { test($0.value, items[0]) } == 1 ? (path, items[0]) : nil
      }
      for (path, item) in found { take(item, for: path) }
    }
  }

  // Tables.

  /// A table is told by its columns and the names of its rows, some of which may be others by now.
  private mutating func findTables(_ new: [ImportFile], _ limits: MarkupLimits, _ reader: inout ImportFileReader) throws {
    guard !lostTables.isEmpty else { return }
    for file in new where file.bytes <= limits.bytes {
      try Task.checkCancellation()
      guard let data = try? reader.content(of: file), let table = try? CSVReader.read(data, limits: limits), let head = table.rows.first else { continue }
      let (columns, titles) = (Set(head.dropFirst().map(OptionList.key)), Set(table.rows.dropFirst().map { RowMatcher.exact($0.first ?? "") }))
      func likeness(_ item: Int) -> Double {
        let content = record.items[item]
        let own = Set((content.database?.properties ?? []).map { OptionList.key($0.name) })
        let rows = Set((record.rows[content.page.id] ?? []).map { RowMatcher.exact(record.items[$0].page.title) })
        func share(_ one: Set<String>, _ other: Set<String>) -> Double {
          one.isEmpty && other.isEmpty ? 1 : Double(one.intersection(other).count) / Double(one.union(other).count)
        }
        return share(columns, own) + share(titles, rows)
      }
      guard let best = lostTables.map({ (item: $0, value: likeness($0)) }).max(by: { ($0.value, $1.item) < ($1.value, $0.item) }), best.value >= 1 else { continue }
      tables[file.path] = best.item
      lostTables.removeAll { $0 == best.item }
    }
  }

  // Folders.

  /// A folder that is not in the record is the one that most of its files were in, if that is gone.
  private mutating func matchFolders() {
    var votes = [String: [String: Int]]()
    let found = pages.map { ($0, record.path(record.items[$1].path)) } + tables.map { ($0, record.path(record.items[$1].table)) }
    for (now, old) in found {
      guard let old else { continue }
      votes[ImportPath.folder(of: now), default: [:]][ImportPath.folder(of: old), default: 0] += 1
      // The folder of what is inside a page has the name of the page's file.
      if let folder = record.path(record.items[pages[now] ?? tables[now] ?? 0].folder) { votes[FileType.stem(of: now), default: [:]][folder, default: 0] += 1 }
    }
    for (now, olds) in votes.sorted(by: { $0.key < $1.key }) {
      guard let best = olds.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { continue }
      pair(now, best.key)
    }
  }

  private mutating func pair(_ now: String, _ old: String) {
    var (now, old) = (now, old)
    let taken = Set(renamed.values)
    while now != old, !now.isEmpty, !old.isEmpty, current.contains(now), !current.contains(old), record.item(ofFolder: now) == nil, renamed[now] == nil, !taken.contains(old) {
      renamed[now] = old
      guard ImportPath.name(of: now) == ImportPath.name(of: old) else { return }
      (now, old) = (ImportPath.folder(of: now), ImportPath.folder(of: old))
    }
  }

  /// The path something had before the folders around it were renamed.
  private func old(_ path: String) -> String {
    var folder = ImportPath.folder(of: path)
    while !folder.isEmpty {
      if let old = renamed[folder] { return old + path.dropFirstBytes(folder.utf8.count) }
      folder = ImportPath.folder(of: folder)
    }
    return path
  }

  /// Files that were changed themselves, in a folder that has another name.
  private mutating func follow(_ new: [ImportFile]) {
    guard !renamed.isEmpty else { return }
    for file in new {
      let path = old(file.path)
      guard path != file.path else { continue }
      if pages[file.path] == nil, let item = record.item(ofPage: path), lostPages.contains(item) { take(item, for: file.path) }
      if tables[file.path] == nil, let item = record.item(ofTable: path), lostTables.contains(item) {
        tables[file.path] = item
        lostTables.removeAll { $0 == item }
      }
      if attachments[file.path] == nil, record.files[path] != nil, !attachments.values.contains(path) { attachments[file.path] = path }
    }
  }

  /// A folder without anything in it has nothing but its place.
  private mutating func matchEmpty(_ empty: [String], _ lost: [Int]) {
    func isOpen(_ path: String) -> Bool { record.item(ofFolder: path) == nil && folders[path] == nil }
    let left = lost.filter { item in record.items[item].page.variant == .folder && !folders.values.contains(item) }
    for folder in empty where isOpen(folder) {
      let place = ImportPath.folder(of: folder)
      let found = left.filter { ImportPath.folder(of: record.path(record.items[$0].folder) ?? "") == renamed[place] ?? place }
      if found.count == 1, empty.count(where: { isOpen($0) && ImportPath.folder(of: $0) == place }) == 1 { folders[folder] = found[0] }
    }
  }

  // Attachments.

  /// One of a size that no other has.
  private mutating func findAttachments(_ new: [ImportFile], _ lost: [String]) {
    struct Kind: Hashable {
      let bytes: Int
      let suffix: String
    }
    let taken = Set(attachments.values)
    let old = Dictionary(grouping: lost.filter { !taken.contains($0) }) { Kind(bytes: record.files[$0]?.bytes ?? 0, suffix: FileType.suffix(of: $0)) }
    let now = Dictionary(grouping: new.filter { attachments[$0.path] == nil }) { Kind(bytes: $0.bytes, suffix: FileType.suffix(of: $0.name)) }
    for (kind, files) in now { if files.count == 1, let paths = old[kind], paths.count == 1 { attachments[files[0].path] = paths[0] } }
  }

  // Places.

  private mutating func noteRehoused() {
    for (now, item) in pages.merging(tables, uniquingKeysWith: { first, _ in first }) {
      let entry = record.items[item]
      guard let path = record.path(entry.table) ?? record.path(entry.path), !entry.page.place.container.isDatabase else { continue }
      if ImportPath.folder(of: old(now)) != ImportPath.folder(of: path) { rehoused.insert(item) }
    }
  }
}

extension String {
  fileprivate func dropFirstBytes(_ count: Int) -> Substring { self[utf8.index(startIndex, offsetBy: count)...] }
}
