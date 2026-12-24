import Foundation
import ShadowCore
import ShadowSync
import Synchronization
import Testing

@testable import FolioCore

/// Blocks as lines a test can be read by: the type, what sets the block apart, its text, and two spaces for each level. Styles stand in braces, as in `{bi:both}`.
func outline(_ branches: [BlockBranch], _ depth: Int = 0) -> String {
  branches.map { branch in
    let block = branch.block
    var line = String(repeating: "  ", count: depth) + block.type.rawValue
    if block.type == .todo { line += block.isChecked ? "[x]" : "[ ]" }
    let attributes = block.attributes
    if let color = attributes.color { line += " color=\(color.rawValue)" }
    if attributes.isToggleable { line += " toggle" }
    switch attributes.icon {
    case .emoji(let icon): line += " icon=\(icon)"
    case .symbol(let name, let color): line += " icon=\(name)\(color.map { "," + $0.rawValue } ?? "")"
    case .image: line += " icon=image"
    case .unsupported: line += " icon=?"
    case nil: break
    }
    if let language = attributes.language { line += " language=\(language)" }
    if let file = attributes.file { line += " file=\(file.name)" }
    if let width = attributes.widthPermille { line += " width=\(width)" }
    if let share = attributes.columnPermille { line += " share=\(share)" }
    if let url = attributes.url { line += " url=\(url)" }
    if let title = attributes.linkTitle { line += " title=\(title)" }
    if let summary = attributes.linkSummary { line += " summary=\(summary)" }
    if attributes.page != nil { line += " page" }
    if attributes.hasHeaderRow { line += " headerRow" }
    if attributes.hasHeaderColumn { line += " headerColumn" }
    if !attributes.caption.isEmpty { line += " caption=" + outline(attributes.caption) }
    if block.type == .tableRow { line += " " + rowText(block) }
    if !block.text.isEmpty { line += " " + outline(block.text) }
    return ([line] + (branch.children.isEmpty ? [] : [outline(branch.children, depth + 1)])).joined(separator: "\n")
  }.joined(separator: "\n")
}

private func rowText(_ block: Block) -> String {
  let cells = block.attributes.cells
  let last = cells.keys.compactMap { Int($0.dropFirst()) }.max() ?? 0
  return (0..<last).map { cells["c\($0 + 1)"].map(outline) ?? "" }.joined(separator: " | ")
}

func outline(_ text: RichText) -> String {
  text.spans.map { span in
    let words = span.text.replacing("\n", with: "⏎")
    guard span.style != .plain else { return words }
    var marks = span.style.marks.letters
    if let color = span.style.color { marks += "." + color.rawValue }
    if let highlight = span.style.highlight { marks += "=" + highlight.rawValue }
    switch span.style.target {
    case .url(let url): marks += "→" + url
    case .page: marks += "→page"
    case .block: marks += "→block"
    case .date(let date): marks += "→" + date.text
    case nil: break
    }
    return "{\(marks):\(words)}"
  }.joined()
}

/// Files and pages by the address a text names them with.
struct MarkupWorld: Sendable {
  static let page = PageID(UUID(uuid: (1, 1, 1, 1, 1, 1, 7, 1, 8, 1, 1, 1, 1, 1, 1, 1)))
  static let block = BlockID(UUID(uuid: (2, 1, 1, 1, 1, 1, 7, 1, 8, 1, 1, 1, 1, 1, 1, 1)))

  /// An id of its own for each name.
  static func blob(_ name: String) -> BlobID {
    BlobID(["a", "b"].map { derivedID("test.folio.markup." + $0, name).lowercasedString.filter { $0 != "-" } }.joined()) ?? .random()
  }

  static func file(_ name: String) -> FileReference {
    let types = ["png": "public.png", "jpg": "public.jpeg", "pdf": "com.adobe.pdf"]
    return FileReference(blob: blob(name), name: name, type: types[String(name.split(separator: ".").last ?? "")] ?? "public.data", bytes: 3)
  }

  static let resolver = MarkupResolver(
    target: { address in
      if address == "Other" || address == "Other%20Page.md" || address == "Other%20Page.html" { return .page(page) }
      if address == "Other%20Page.md#part" { return .block(page, block) }
      return nil
    },
    file: { address in
      guard let path = MarkupAddress.relative(address)?.path, ["png", "jpg", "pdf"].contains(path.split(separator: ".").last ?? "") else { return nil }
      return file(String(path.split(separator: "/").last ?? ""))
    })

  static let links = MarkupLinks(
    page: { page, block in MarkupLink(address: block == nil ? "Other%20Page.md" : "Other%20Page.md#part") }, file: { "files/" + MarkupAddress.encoded(path: $0.name) })
}

extension MarkdownReader {
  static func outline(_ text: String, _ change: (inout Options) -> Void = { _ in }) throws -> String {
    var options = Options()
    options.resolver = MarkupWorld.resolver
    change(&options)
    return FolioCoreTests.outline(try read(text, options: options).branches)
  }
}

extension HTMLReader {
  static func document(_ html: String, _ change: (inout Options) -> Void = { _ in }) throws -> HTMLDocument {
    var options = Options()
    options.resolver = MarkupWorld.resolver
    change(&options)
    return try read(html, options: options)
  }

  static func outline(_ html: String) throws -> String { FolioCoreTests.outline(try document(html).branches) }
}

/// Ids that count up, so that a test can tell them from random ones.
final class IDCounter: Sendable {
  private let count = Mutex<UInt32>(0)

  func next() -> UUID {
    let number = count.withLock { count in
      count += 1
      return count
    }
    return UUID(
      uuid: (
        0, 0, 0, 0, 0, 0, 0x70, 0, 0x80, 0, 0, 0, UInt8(truncatingIfNeeded: number >> 24), UInt8(truncatingIfNeeded: number >> 16), UInt8(truncatingIfNeeded: number >> 8),
        UInt8(truncatingIfNeeded: number)
      ))
  }
}

/// Shows both outlines when they differ, line by line.
func expect(_ found: String, is wanted: String, _ location: SourceLocation = #_sourceLocation) {
  if found != wanted { Issue.record("wanted\n\(wanted)\nand found\n\(found)", sourceLocation: location) }
}

final class LockedStrings: Sendable {
  private let strings = Mutex<[String]>([])

  var all: [String] { strings.withLock { $0 } }
  func append(_ text: String) { strings.withLock { $0.append(text) } }
}
