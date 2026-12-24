import Foundation
import ShadowCore
import Synchronization

@testable import FolioCore

/// Pages written as text: one line for each block, `type words`, set in by two spaces for each level. A test names a block by its words.
enum Sketch {
  static let types: [(name: String, type: BlockType, toggleable: Bool, isChecked: Bool)] = [
    ("p", .paragraph, false, false), ("h1", .heading1, false, false), ("h2", .heading2, false, false), ("h3", .heading3, false, false), ("fold1", .heading1, true, false),
    ("fold2", .heading2, true, false), ("fold3", .heading3, true, false), ("b", .bulleted, false, false), ("n", .numbered, false, false), ("todo", .todo, false, false),
    ("done", .todo, false, true), ("toggle", .toggle, false, false), ("quote", .quote, false, false), ("callout", .callout, false, false), ("code", .code, false, false),
    ("divider", .divider, false, false), ("image", .image, false, false), ("file", .file, false, false), ("table", .table, false, false), ("row", .tableRow, false, false),
    ("columns", .columns, false, false), ("column", .column, false, false), ("link", .pageLink, false, false), ("view", .databaseView, false, false),
    ("contents", .contents, false, false), ("condition", .conditional, false, false), ("bookmark", .bookmark, false, false), ("synced", .synced, false, false),
  ]

  static func branches(_ text: String, _ makeID: () -> UUID = { UUID.v7() }) -> [BlockBranch] {
    var lines = text.split(separator: "\n").map { line in (depth: line.prefix { $0 == " " }.count / 2, text: String(line.drop { $0 == " " })) }[...]
    func read(_ depth: Int) -> [BlockBranch] {
      var result = [BlockBranch]()
      while let line = lines.first, line.depth == depth {
        lines.removeFirst()
        let parts = line.text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        guard let match = types.first(where: { $0.name == parts[0] }) else { preconditionFailure("\(parts[0]) is a type") }
        let words = parts.count > 1 ? String(parts[1]).replacingOccurrences(of: "\\n", with: "\n") : ""
        var block = Block(id: BlockID(makeID()), match.type, match.type.hasText ? RichText(words) : .empty, isChecked: match.isChecked)
        if match.toggleable { block.attributes.isToggleable = true }
        if match.type == .table { block.attributes.tableColumns = words.split(separator: " ").map { TableColumn(id: String($0)) } }
        if match.type == .tableRow {
          for part in words.split(separator: " ") {
            let cell = part.split(separator: "=", maxSplits: 1)
            block.attributes.cells[String(cell[0])] = RichText(String(cell[1]))
          }
        }
        if match.type.hasCaption { block.attributes.caption = RichText(words) }
        result.append(BlockBranch(block, read(depth + 1)))
      }
      return result
    }
    return read(0)
  }

  static func text(_ tree: BlockTree) -> String { text(tree.branches) }

  static func text(_ branches: [BlockBranch], _ depth: Int = 0) -> String {
    branches.map { branch in
      let block = branch.block
      let name =
        types.first {
          .known($0.type) == block.type && $0.toggleable == (block.type.known?.isHeading ?? false && block.attributes.isToggleable)
            && $0.isChecked == (block.type == .todo && block.isChecked)
        }?.name ?? block.type.rawValue
      let words =
        switch block.type.known {
        case .table: block.attributes.tableColumns.map(\.id).joined(separator: " ")
        case .tableRow: block.attributes.cells.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.plain)" }.joined(separator: " ")
        case .image, .file, .bookmark: block.attributes.caption.plain
        default: block.text.plain.replacingOccurrences(of: "\n", with: "\\n")
        }
      let line = String(repeating: "  ", count: depth) + name + (words.isEmpty ? "" : " " + words)
      return ([line] + (branch.children.isEmpty ? [] : [text(branch.children, depth + 1)])).joined(separator: "\n")
    }.joined(separator: "\n")
  }
}

final class TestIDs: Sendable {
  private let count = Mutex<UInt64>(0)
  private let seed: UInt64

  init(seed: UInt64 = 0) { self.seed = seed }

  func next() -> UUID {
    let count = count.withLock { count in
      count += 1
      return count
    }
    return derivedID("test.folio.editor", "\(seed)|\(count)")
  }
}

extension EditorState {
  init(sketch: String, seed: UInt64 = 0) {
    let ids = TestIDs(seed: seed)
    self.init(BlockTree(PageID(ids.next()), Sketch.branches(sketch, ids.next)), makeID: { ids.next() })
  }

  var sketch: String { Sketch.text(tree) }

  /// The block with these words, or of this type when it holds none.
  func id(_ words: String) -> BlockID {
    let found = tree.ordered.first { id in
      guard let block = tree[id] else { return false }
      return block.text.plain == words || (!block.attributes.caption.isEmpty && block.attributes.caption.plain == words)
        || (block.text.isEmpty && Sketch.types.contains { $0.name == words && .known($0.type) == block.type })
    }
    guard let found else { preconditionFailure("No block reads \(words) in\n\(sketch)") }
    return found
  }

  mutating func caret(_ words: String, _ offset: Int = 0) { select(.caret(id(words), offset)) }

  mutating func type(_ characters: String, at now: Date = .distantPast, shortcuts: Bool = false) {
    for character in characters {
      guard case .text(let current) = selection else { return }
      insertText(String(character), in: current.place, at: now)
      if shortcuts { applyShortcut() }
    }
  }
}

extension EditorSelection {
  /// The offset of a caret in a block's own text.
  func caret(in id: BlockID) -> Int? {
    guard case .text(let current) = self, current.place == .text(id), current.isCaret else { return nil }
    return current.range.lowerBound
  }
}
