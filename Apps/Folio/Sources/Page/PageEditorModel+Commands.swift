import FolioCore
import Foundation

/// The commands of the menus, the format bar and the block menu, whichever asked.
extension PageEditorModel {
  /// The caret's block, or the blocks selected.
  var targets: [BlockID] { selection.blockIDs }

  func run(_ command: EditorCommand) {
    let ids = editor.selection.blockIDs
    switch command {
    case .bold: restyle(.toggle(.bold))
    case .italic: restyle(.toggle(.italic))
    case .underline: restyle(.toggle(.underline))
    case .strikethrough: restyle(.toggle(.strikethrough))
    case .code: restyle(.toggle(.code))
    case .highlight: restyle(.highlight(isHighlighted ? nil : .yellow))
    case .link: request = .link
    case .text: perform { $0.turnInto(.paragraph, ids) }
    case .heading1: perform { $0.turnInto(.heading1, ids) }
    case .heading2: perform { $0.turnInto(.heading2, ids) }
    case .heading3: perform { $0.turnInto(.heading3, ids) }
    case .bulletedList: perform { $0.turnInto(.bulleted, ids) }
    case .numberedList: perform { $0.turnInto(.numbered, ids) }
    case .todo: perform { $0.turnInto(.todo, ids) }
    case .toggle: perform { $0.turnInto(.toggle, ids) }
    case .quote: perform { $0.turnInto(.quote, ids) }
    case .callout: perform { $0.turnInto(.callout, ids) }
    case .codeBlock: perform { $0.turnInto(.code, ids) }
    case .indent: perform { $0.indent(ids) }
    case .outdent: perform { $0.outdent(ids) }
    case .moveUp: perform { $0.moveUp(ids) }
    case .moveDown: perform { $0.moveDown(ids) }
    case .duplicate: perform { $0.duplicate(ids) }
    case .toggleCheck: perform { $0.toggleCheck(ids) }
    case .insertImage: request = .need(.image)
    case .insertFile: request = .need(.file)
    case .insertTable: perform { $0.insertTable() }
    case .insertDivider: perform { $0.insertBlock(BlockBranch(Block(.divider))) }
    case .insertPage: request = .need(.newPage)
    case .insertDatabase: request = .need(.newDatabase)
    case .insertDate: request = .need(.mentionDate)
    case .insertTemplate: request = .template
    }
  }

  /// From the slash menu, or from an insert button without a typed slash. One that needs something from outside the page asks for it.
  func run(_ command: SlashCommand) {
    var need: SlashCommand.Need?
    perform { editor in
      switch editor.apply(command) {
      case .done(let selection): return selection
      case .asks(let asked):
        need = asked
        return editor.selection
      case nil: return nil
      }
    }
    if let need { request = .need(need) }
  }

  /// Puts what was picked where the caret was when the page asked.
  func insert(_ block: Block) { perform { $0.insertBlock(BlockBranch(block)) } }

  func paste(_ content: PastedContent) {
    switch content {
    case .blocks(let branches): perform { $0.paste(branches) }
    case .plain(let words): paste(words)
    case .url(let url): paste(url)
    case .image, .files: attach(content)
    }
  }

  private func paste(_ words: String) {
    let lines = words.split(omittingEmptySubsequences: false) { $0.isNewline }
    guard case .text(let current) = editor.selection else { return paste(lines: lines) }
    switch current.place {
    case .cell where lines.count > 1 || words.contains("\t"): perform { $0.paste(grid: GridText.rows(words)) }
    case .text(let id) where lines.count > 1 && editor.tree[id]?.type != .known(.code): paste(lines: lines)
    default: perform { $0.insertText(words, replacing: current.range, in: current.place, at: .now) }
    }
  }

  private func paste(lines: [Substring]) {
    let blocks = lines.filter { !$0.isEmpty }.map { BlockBranch(Block(.paragraph, RichText(String($0)))) }
    perform { $0.paste(blocks) }
  }

  /// Over words an address becomes their link; elsewhere it is written out as one.
  private func paste(_ url: URL) {
    let address = url.absoluteString
    guard case .text(let current) = editor.selection else { return insert(Self.bookmark(url)) }
    guard current.isCaret else {
      perform { $0.setLink(address) }
      return
    }
    var style = InlineStyle()
    style.target = .url(address)
    perform { $0.replaceText(at: current, with: RichText(address, style)) }
  }

  private static func bookmark(_ url: URL) -> Block {
    var block = Block(.bookmark)
    block.attributes.url = url.absoluteString
    return block
  }

  private var isHighlighted: Bool {
    guard case .text(let current) = editor.selection, let text = editor.tree.text(at: current.place) else { return false }
    let spans = text.slice(current.range).spans
    return !spans.isEmpty && spans.allSatisfy { $0.style.highlight != nil }
  }
}
