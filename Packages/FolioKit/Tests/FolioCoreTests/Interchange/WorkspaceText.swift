import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import FolioCore

/// Everything that is under some pages, in words, so that two workspaces can be compared whose ids are others: what an id stands for is named by where it is.
struct WorkspaceText {
  /// The pages in their order with a line for everything about them.
  private(set) var pages: [(name: String, title: String, lines: [String])] = []

  /// Without `roots` the whole workspace, but the trash.
  init(_ desk: TestDesk, _ roots: [PageID]? = nil) async throws {
    var bundle = try await desk.workspace.read { reads in try reads.bundle(of: try roots ?? reads.pages(in: .workspace).filter { $0.trashedAt == nil }.map(\.id)) }
    if let roots {
      bundle.roots = roots
      for id in roots { bundle.pages[id]?.page.place.container = .workspace }
    }
    let tags = try await desk.workspace.read { reads in try reads.tags() }
    // A page has its tags in the order it was given them in, and values also when it is no row any more.
    let properties = Set(bundle.pages.values.flatMap { $0.database?.properties.map(\.id) ?? [] })
    for id in bundle.pages.keys {
      bundle.pages[id]?.cells = try await desk.workspace.read { try $0.cells(of: id).filter { properties.contains($0.key) } }
      bundle.pages[id]?.tags = try await desk.workspace.read { try $0.pageTags(of: id).sorted { ($0.addedAt, $0.tag) < ($1.addedAt, $1.tag) }.map(\.tag) }
    }
    let tree = PageTree(bundle)
    var names = Dictionary(uniqueKeysWithValues: tags.map { ($0.id.text, "tag \($0.name)") })
    var counts = [String: Int]()
    func name(_ id: String, _ name: String) {
      counts[name, default: 0] += 1
      names[id] = name + (counts[name] == 1 ? "" : "~\(counts[name] ?? 0)")
    }
    var blobs = Set<BlobID>()
    for id in tree.ordered {
      guard let content = bundle.pages[id] else { continue }
      name(id.text, (content.page.place.container.parent.flatMap { names[$0.text] } ?? "") + "/" + content.page.title)
      let page = names[id.text] ?? ""
      for (index, block) in content.blocks.ordered.enumerated() { names[block.text] = "\(page)#\(index)" }
      for property in content.database?.properties ?? [] { name(property.id.text, "\(page).\(property.name)") }
      for option in content.database?.options ?? [] { name(option.id.text, "\(names[option.property.text] ?? "?")=\(option.name)") }
      for view in content.database?.views ?? [] { name(view.id.text, "\(page):\(view.name)") }
      blobs.formUnion(content.fileNames.map(\.blob))
    }
    for blob in blobs { names[blob.description] = try await desk.workspace.localURL(of: blob).map { "file " + sha256Hex(try Data(contentsOf: $0)).prefix(8) } ?? "no file" }
    let writer = Writer(names: names)
    for id in tree.ordered {
      guard let content = bundle.pages[id] else { continue }
      pages.append((writer.name(id.text), content.page.title, writer.lines(of: content)))
    }
  }

  var names: [String] { pages.map(\.name) }

  subscript(name: String) -> [String] { pages.first { $0.name == name }?.lines ?? [] }

  mutating func edit(_ change: (_ name: String, _ line: String) -> String?) {
    for index in pages.indices { pages[index].lines = pages[index].lines.compactMap { change(pages[index].name, $0) } }
  }

  /// Puts lines in place of one that has to be there once.
  mutating func replace(_ line: String, in name: String, with lines: String..., location: SourceLocation = #_sourceLocation) {
    guard let page = pages.firstIndex(where: { $0.name == name }), let index = pages[page].lines.firstIndex(of: line) else {
      Issue.record("\(line) is not in \(self[name])", sourceLocation: location)
      return
    }
    pages[page].lines.replaceSubrange(index...index, with: lines)
  }

  /// Puts a line at the end of pages.
  mutating func append(_ line: String, where isWanted: (_ name: String, _ title: String) -> Bool) {
    for index in pages.indices where isWanted(pages[index].name, pages[index].title) { pages[index].lines.append(line) }
  }

  mutating func remove(_ name: String) { pages.removeAll { $0.name == name } }

  /// What is not the same in the other one, page by page.
  func differences(to other: WorkspaceText) -> [String] {
    if names != other.names { return ["the pages \(names) are \(other.names)"] }
    return zip(pages, other.pages).flatMap { own, found in
      let change = found.lines.difference(from: own.lines)
      return change.removals.prefix(3).map { "\(own.name) had " + Self.line($0) } + change.insertions.prefix(3).map { "\(own.name) has " + Self.line($0) }
    }
  }

  private static func line(_ change: CollectionDifference<String>.Change) -> String {
    switch change {
    case .insert(let offset, let line, _), .remove(let offset, let line, _): "\(offset): \(line)"
    }
  }

  private struct Writer {
    /// Where a page stands is told by its name, and nobody sees the ids of ranks and table columns.
    private static let unsaid: Set<String> = ["rank", "place", "parent", "container", "favorite", "database", "property"]

    let names: [String: String]

    func name(_ id: String) -> String { names[id] ?? "?" }

    func lines(of content: PageContent) -> [String] {
      var lines = ["page " + members(content.page), "tags " + content.tags.compactMap { names[$0.text] }.joined(separator: ", ")]
      let database = content.database
      lines += (database?.properties ?? []).map { "property \(name($0.id.text)) \(members($0))" }
      lines += (database?.options ?? []).map { "option \(name($0.id.text)) \(members($0))" }
      lines += (database?.views ?? []).map { "view \(name($0.id.text)) \(members($0))" }
      lines += content.cells.map { "cell \(name($0.key.text)) \(text($0.value.stored))" }.sorted()
      lines += content.blocks.branches.flatMap { self.lines(of: $0, depth: 0, [:]) }
      return lines
    }

    private func members(_ record: some FolioRecord) -> String {
      let members = Dictionary(uniqueKeysWithValues: record.members.values.map { ($0.key.description, $0.value) }.filter { !Self.unsaid.contains($0.0) })
      return text(.object(members))
    }

    private func lines(of branch: BlockBranch, depth: Int, _ columns: [String: String]) -> [String] {
      var block = branch.block
      let caption = block.attributes.caption
      let cells = block.attributes.cells
      var columns = columns
      if !block.attributes.tableColumns.isEmpty {
        columns = Dictionary(block.attributes.tableColumns.enumerated().map { ($1.id, "\($0)") }) { first, _ in first }
        block.attributes.tableColumns = block.attributes.tableColumns.enumerated().map { TableColumn(id: "\($0)", width: $1.width) }
      }
      if !cells.isEmpty { block.attributes.cells = [:] }
      if !caption.isEmpty { block.attributes.caption = .empty }
      let words = block.type.rawValue + (block.isChecked ? "+" : "") + (block.attributes.isEmpty ? "" : " " + text(block.attributes.stored))
      let inside = cells.filter { !$0.value.isEmpty }.map { "\(columns[$0] ?? $0)=\(text($1))" }.sorted()
      return [String(repeating: "  ", count: depth) + ([words, text(block.text)] + inside + (caption.isEmpty ? [] : ["caption " + text(caption)])).joined(separator: " ")]
        + branch.children.flatMap { lines(of: $0, depth: depth + 1, columns) }
    }

    /// The words of a link to a page are its title at any time.
    private func text(_ text: RichText) -> String {
      text.spans.map { span in
        let style = span.style
        let marks = [
          style.marks.isEmpty ? "" : "\(style.marks.rawValue)", style.color.map { "color \($0.rawValue)" } ?? "", style.highlight.map { "highlight \($0.rawValue)" } ?? "",
          target(style.target),
        ].filter { !$0.isEmpty }.joined(separator: ", ")
        return (style.isMention ? "" : span.text.debugDescription) + (marks.isEmpty ? "" : "{\(marks)}")
      }.joined()
    }

    private func target(_ target: InlineTarget?) -> String {
      switch target {
      case .page(let page): "to \(name(page.text))"
      case .block(let page, let block): "to \(names[block.text] ?? name(page.text) + "#gone")"
      case .url(let url): "to \(url)"
      case .date(let date): "on \(date.text)"
      case nil: ""
      }
    }

    /// Ids stand in members by themselves, as keys and within formulas.
    private func text(_ value: JSONValue) -> String {
      func named(_ text: String) -> String {
        if let name = names[text] { return name }
        guard text.utf8.count > 36 else { return text }
        return text.replacing(/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/) { names[String($0.output)] ?? "?" }
      }
      func mapped(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let text): .string(named(text))
        case .array(let values): .array(values.map(mapped))
        case .object(let members): .object(Dictionary(members.map { (named($0.key), mapped($0.value)) }) { first, _ in first })
        default: value
        }
      }
      return String(decoding: CanonicalJSON.encode(mapped(value)), as: UTF8.self)
    }
  }
}
