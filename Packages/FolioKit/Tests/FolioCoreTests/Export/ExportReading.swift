import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import FolioCore

/// Puts a workspace together again from nothing but the files of an export, as far as an import has to go for it: every page's words from its own file, every value from
/// the tables, and the rest from `folio.json` under the conditions it states.
struct ExportReading {
  private(set) var pages: [PageID: PageContent] = [:]
  private(set) var tags: [TagID: TagRecord] = [:]
  /// The pages whose blocks came from their own file, so that their blocks have ids of their own.
  private(set) var fromText = Set<PageID>()
  /// What does not agree between two files that say the same.
  private(set) var contradictions = [String]()

  init(_ files: ExportedFiles) throws {
    let sidecar = try files.sidecar()
    tags = Dictionary(uniqueKeysWithValues: sidecar.tags.map { ($0.id, $0) })
    var places = [String: PageID]()
    for item in sidecar.items { for path in [item.table, item.path, item.folder].compactMap(\.self) where places[path] == nil { places[path] = item.page.id } }
    var slugs = [String: InlineTarget]()
    var texts = [PageID: MarkdownDocument]()
    // Links are looked up twice, since a heading is only known once its page has been read.
    for _ in 0..<2 {
      for item in sidecar.items {
        guard let path = item.path else { continue }
        let data = try files.data(path)
        if sha256Hex(data) != item.digest { contradictions.append("the digest of \(path)") }
        var options = MarkdownReader.Options()
        options.takesTitle = true
        let (known, headings) = (places, slugs)
        options.resolver = MarkupResolver(
          target: { address in
            guard let (target, fragment) = Self.resolve(address, from: path) else { return nil }
            return fragment.flatMap { headings[target + "#" + $0] } ?? known[target].map { .page($0) }
          }, file: { address in Self.resolve(address, from: path).flatMap { sidecar.files[$0.path] } })
        let document = try MarkdownReader.read(String(decoding: data, as: UTF8.self), options: options)
        texts[item.page.id] = document
        var taken = HeadingSlugs()
        _ = taken.next(item.page.title)
        (item.blocks ?? document.branches).visit { block in
          guard block.type.known?.isHeading ?? false, !block.text.isBlank else { return }
          let slug = taken.next(block.text.plain)
          if slugs[path + "#" + slug] == nil { slugs[path + "#" + slug] = .block(item.page.id, block.id) }
        }
      }
    }
    for item in sidecar.items {
      if item.path != nil, item.blocks == nil { fromText.insert(item.page.id) }
      let branches = item.blocks ?? texts[item.page.id]?.branches ?? []
      pages[item.page.id] = PageContent(item.page, blocks: BlockTree(item.page.id, branches), tags: item.tags, cells: item.cells, database: item.database)
      if let document = texts[item.page.id] { check(document.frontMatter, item, sidecar) }
      if let folder = item.folder, item.page.variant == .folder, files.entries[folder + "/"] == nil { contradictions.append("the folder of \(folder)") }
      if let table = item.table { check(try CSVReader.read(files.data(table)).rows, item, sidecar) }
    }
    for path in sidecar.files.keys where files.entries[path] == nil { contradictions.append("\(path) is missing") }
  }

  private mutating func check(_ fields: [MarkupField], _ item: ExportSidecar.Item, _ sidecar: ExportSidecar) {
    func words(_ text: String) -> String {
      String(String.UnicodeScalarView(text.withPlainBreaks.unicodeScalars.filter { $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\t" }))
    }
    let title = words(item.page.title)
    if fields["title"]?.text ?? "" != title { contradictions.append("the title of \(title): \(fields["title"]?.values ?? [])") }
    let named = item.tags.compactMap { tags[$0]?.name }.filter { !$0.allSatisfy(\.isWhitespace) }.map(words)
    if (fields["tags"]?.values ?? []) != named { contradictions.append("the tags of \(title): \(fields["tags"]?.values ?? []) in place of \(named)") }
    guard case .database(let database) = item.page.place.container, let properties = sidecar.items.first(where: { $0.page.id == database })?.database?.properties else { return }
    for property in properties
    where properties.count(where: { $0.name.lowercased() == property.name.lowercased() }) == 1 && !["tags", "title"].contains(property.name.lowercased()) {
      let text = fields.first { $0.name == property.name }?.text ?? ""
      if text != item.written[property.id] ?? "" { contradictions.append("\(property.name) of \(title): \(text) and \(item.written[property.id] ?? "")") }
    }
  }

  /// The rows of a table are the pages of its database in the order of the record.
  private mutating func check(_ rows: [[String]], _ item: ExportSidecar.Item, _ sidecar: ExportSidecar) {
    let pages = sidecar.items.filter { $0.page.place.container == .database(item.page.id) }
    let names = item.database?.properties.map(\.name) ?? []
    guard rows.count == pages.count + 1, rows[0] == ["Name"] + names else { return contradictions.append("the shape of \(item.table ?? "")") }
    for (row, page) in zip(rows.dropFirst(), pages) {
      let wanted = [page.page.title.withPlainBreaks] + (item.database?.properties.map { page.written[$0.id] ?? "" } ?? [])
      if row != wanted { contradictions.append("\(row) in place of \(wanted)") }
    }
  }

  static func resolve(_ address: String, from path: String) -> (path: String, fragment: String?)? {
    guard let (target, fragment) = MarkupAddress.relative(address) else { return nil }
    var parts = path.unicodeScalars.split(separator: "/").dropLast().map(String.init)
    if target.isEmpty { return (path, fragment) }
    for part in target.unicodeScalars.split(separator: "/").map(String.init) {
      if part == ".." { if parts.popLast() == nil { return nil } } else if part != "." { parts.append(part) }
    }
    return (parts.joined(separator: "/"), fragment)
  }
}

/// Shows every problem in full.
func expectNone(_ problems: [String], _ location: SourceLocation = #_sourceLocation) {
  for problem in problems.prefix(6) { Issue.record("\(problem)", sourceLocation: location) }
}

extension TestDesk {
  /// Exports pages, reads the files and tells what is not as it was.
  func roundTrip(_ scope: ExportScope, _ roots: [PageID]? = nil, formulas: FormulaCompiler? = nil) async throws -> (files: ExportedFiles, differences: [String], fromText: Int) {
    let files = try await export(scope, formulas: formulas)
    let read = try ExportReading(files)
    let sidecar = try files.sidecar()
    let bundle = try await workspace.read { try $0.bundle(of: roots ?? sidecar.roots) }
    var differences = read.contradictions
    if Set(read.pages.keys) != Set(bundle.pages.keys) { differences.append("\(read.pages.count) pages in place of \(bundle.pages.count)") }
    for (id, wanted) in bundle.pages {
      guard let found = read.pages[id] else { continue }
      let title = wanted.page.title
      if found.page != wanted.page, !sidecar.roots.contains(id) { differences.append("the record of \(title)") }
      if Set(found.tags) != Set(wanted.tags.filter { bundle.tags[$0] != nil }) { differences.append("the tags of \(title)") }
      if found.database != wanted.database { differences.append("the database of \(title)") }
      let cells = wanted.cells.filter { cell in bundle.pages.values.contains { $0.database?.properties.contains { $0.id == cell.key } ?? false } }
      if found.cells != cells { differences.append("the cells of \(title)") }
      if read.fromText.contains(id) {
        if let mismatch = OutlineMismatch(wanted.blocks.branches.named(bundle), found.blocks.branches.named(bundle), title) { differences.append(mismatch.description) }
      } else if found.blocks.branches != wanted.blocks.branches {
        differences.append("the blocks of \(title)")
      }
    }
    return (files, differences, read.fromText.count)
  }
}

extension [BlockBranch] {
  /// Links to pages have the title of their page for a text.
  func named(_ bundle: ContentBundle) -> [BlockBranch] {
    func named(_ text: RichText) -> RichText {
      RichText(
        text.spans.map { span in
          switch span.style.target {
          case .page(let page), .block(let page, _): InlineSpan((bundle.pages[page]?.page.title ?? "") + page.text, span.style)
          default: span
          }
        })
    }
    return map { branch in
      var block = branch.block
      block.text = named(block.text)
      if !block.attributes.caption.isEmpty { block.attributes.caption = named(block.attributes.caption) }
      for (id, cell) in block.attributes.cells { block.attributes.cells[id] = named(cell) }
      return BlockBranch(block, branch.children.named(bundle))
    }
  }
}
