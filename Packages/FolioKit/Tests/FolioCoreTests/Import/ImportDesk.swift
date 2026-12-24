import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import FolioCore

/// A workspace to import into and a folder for the files of a test.
struct ImportDesk {
  let desk: TestDesk
  let folder: ArchiveFolder
  var importer: Importer

  init(seed: UInt64 = 1) throws {
    desk = try TestDesk(seed: seed)
    folder = try ArchiveFolder()
    importer = Importer(desk.workspace)
  }

  static func fixture(_ name: String) -> URL { Fixture.url("import/\(name)") }

  /// Every file of a committed folder by its path in it.
  static func files(of name: String) throws -> [String: Data] {
    let root = fixture(name).path(percentEncoded: false)
    let paths = try FileManager.default.subpathsOfDirectory(atPath: root)
    var files = [String: Data]()
    for path in paths {
      var isFolder = ObjCBool(false)
      _ = FileManager.default.fileExists(atPath: root + "/" + path, isDirectory: &isFolder)
      if !isFolder.boolValue { files[path] = try Data(contentsOf: URL(filePath: root + "/" + path)) }
    }
    return files
  }

  func zip(_ files: [String: Data], as name: String) throws -> URL {
    try folder.write(name) { writer in for (path, data) in files.sorted(by: { $0.key < $1.key }) { try writer.add(data, as: path) } }
  }

  func zip(_ files: [String: String], as name: String) throws -> URL { try zip(files.mapValues { Data($0.utf8) }, as: name) }

  /// The files in a folder on disk.
  func place(_ files: [String: Data], in name: String) throws -> URL {
    let root = folder.url.appending(path: name, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (path, data) in files {
      let url = root.appending(path: path, directoryHint: .notDirectory)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url)
    }
    return root
  }

  func place(_ files: [String: String], in name: String) throws -> URL { try place(files.mapValues { Data($0.utf8) }, in: name) }

  func bring(_ urls: URL..., options: ImportOptions = ImportOptions()) async throws -> ImportedContent {
    let plan = try await importer.plan(urls, options: options)
    let outcome = try await importer.apply(plan)
    return try await content(of: outcome, plan)
  }

  func content(of outcome: ImportOutcome, _ plan: ImportPlan) async throws -> ImportedContent {
    let bundle = try await desk.workspace.read { reads in try reads.bundle(of: outcome.roots) }
    let tags = try await desk.workspace.read { reads in
      let names = Dictionary(uniqueKeysWithValues: try reads.tags().map { ($0.id, $0.name) })
      return try bundle.pages.keys.reduce(into: [PageID: [String]]()) { tags, page in
        tags[page] = try reads.pageTags(of: page).sorted { ($0.addedAt, $0.tag) < ($1.addedAt, $1.tag) }.compactMap { names[$0.tag] }
      }
    }
    return ImportedContent(plan: plan, outcome: outcome, bundle: bundle, tags: tags, desk: desk)
  }
}

/// How many times as long four times as much takes, at best of a few tries: about 4 where the work grows with what there is, 16 where it grows with its square. Unlike a
/// time it says the same on a busy machine.
nonisolated(nonsending) func growth(from size: Int, _ work: (Int) async throws -> Void) async rethrows -> Double {
  let clock = ContinuousClock()
  var best = Double.infinity
  for _ in 0..<4 where best >= 8 {
    let start = clock.now
    try await work(size)
    let between = clock.now
    try await work(size * 4)
    best = min(best, between.duration(to: clock.now) / start.duration(to: between))
  }
  return best
}

/// What came in, read back from the store.
struct ImportedContent {
  let plan: ImportPlan
  let outcome: ImportOutcome
  let bundle: ContentBundle
  /// The names of each page's tags, in the order the page shows them.
  let tags: [PageID: [String]]
  let desk: TestDesk

  func page(_ title: String, _ index: Int = 0) throws -> PageContent {
    let found = bundle.pages.values.filter { $0.page.title == title }.sorted { ($0.page.place.rank, $0.page.id) < ($1.page.place.rank, $1.page.id) }
    try #require(found.count > index, "there is no page \(title) among \(bundle.pages.values.map(\.page.title).sorted())")
    return found[index]
  }

  /// Titles with a sign for what each page is, indented by how deep it is.
  var outline: [String] {
    let tree = PageTree(bundle)
    func lines(_ id: PageID, _ depth: Int) -> [String] {
      guard let page = bundle.pages[id]?.page else { return [] }
      let sign = page.place.container.isDatabase ? "-" : page.variant == .folder ? "/" : page.variant == .database ? "#" : ""
      return [String(repeating: "  ", count: depth) + sign + page.title] + tree.children(of: id).flatMap { lines($0, depth + 1) }
    }
    return bundle.roots.flatMap { lines($0, 0) }
  }

  func title(_ id: PageID?) -> String { id.flatMap { bundle.pages[$0]?.page.title } ?? "?" }

  /// A page's blocks, one line each.
  func lines(_ content: PageContent) -> [String] {
    func text(_ text: RichText) -> String {
      text.spans.map { span in
        switch span.style.target {
        case .page(let page): "[\(span.text)|\(title(page))]"
        case .block(let page, let block): "[\(span.text)|\(title(page))#\(bundle.pages[page]?.blocks[block]?.text.plain ?? "?")]"
        case .url(let url): "[\(span.text)|\(url)]"
        case .date, nil: span.text
        }
      }.joined()
    }
    func lines(_ branches: [BlockBranch], _ depth: Int) -> [String] {
      branches.flatMap { branch in
        let block = branch.block
        var parts = [block.type.rawValue]
        if block.type == .todo { parts[0] += block.isChecked ? "+" : "-" }
        if case .emoji(let icon) = block.attributes.icon { parts.append(icon) }
        if !block.text.isEmpty { parts.append(text(block.text)) }
        if let file = block.attributes.file { parts.append("<\(file.name)>") }
        if let page = block.attributes.page { parts.append("-> \(title(page))") }
        if !block.attributes.cells.isEmpty { parts += block.attributes.cells.sorted { $0.key < $1.key }.map { text($0.value) } }
        return [String(repeating: "  ", count: depth) + parts.joined(separator: " ")] + lines(branch.children, depth + 1)
      }
    }
    return lines(content.blocks.branches, 0)
  }

  /// The columns of a database: names with types.
  func columns(_ database: PageContent) -> [String] { (database.database?.properties ?? []).map { "\($0.name): \($0.type.rawValue)" } }

  /// A row's values by the names of their columns.
  func cells(_ row: PageContent) throws -> [String: String] {
    let database = try #require(row.page.place.container.parent.flatMap { bundle.pages[$0]?.database })
    let names = Dictionary(uniqueKeysWithValues: database.options.map { ($0.id, $0.name) })
    var cells = [String: String]()
    for property in database.properties {
      guard let value = row.cells[property.id] else { continue }
      cells[property.name] =
        switch value {
        case .text(let text): text.plain
        case .number(let number): "\(number)"
        case .option(let option): names[option] ?? "?"
        case .options(let options): options.map { names[$0] ?? "?" }.joined(separator: "|")
        case .date(let date): date.text
        case .checkbox(let isOn): isOn ? "yes" : "no"
        case .files(let files): files.map(\.name).joined(separator: "|")
        case .relation(let pages): pages.map(title).joined(separator: "|")
        default: String(describing: value)
        }
    }
    return cells
  }

  var warnings: [String] { plan.warnings.map { "\($0.kind.rawValue) \($0.file)\($0.detail.isEmpty ? "" : " | \($0.detail)")\($0.count > 1 ? " x\($0.count)" : "")" }.sorted() }

  func warnings(_ kind: ImportWarning.Kind) -> [ImportWarning] { plan.warnings.filter { $0.kind == kind } }

  func content(of file: FileReference?) async throws -> Data? {
    guard let file, let url = try await desk.workspace.localURL(of: file.blob) else { return nil }
    return try Data(contentsOf: url)
  }
}
