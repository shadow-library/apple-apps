import FolioCore
import Foundation

/// The words and symbols of the blocks and of the commands that insert them.
nonisolated enum BlockNames {
  static func title(of command: SlashCommand) -> String {
    switch command.action {
    case .insert(let type, let isToggleable), .turnInto(let type, let isToggleable): title(of: type, isToggleable: isToggleable)
    case .table: title(of: .table)
    case .columns(2): String(localized: "2 Columns", table: "Blocks")
    case .columns(3): String(localized: "3 Columns", table: "Blocks")
    case .columns: String(localized: "4 Columns", table: "Blocks")
    case .ask(let need): title(of: need)
    }
  }

  static func title(of need: SlashCommand.Need) -> String {
    switch need {
    case .image: String(localized: "Image…", table: "Blocks")
    case .file: String(localized: "File…", table: "Blocks")
    case .bookmark: String(localized: "Web Bookmark…", table: "Blocks")
    case .newPage: String(localized: "Subpage", table: "Blocks")
    case .page: String(localized: "Link to Page…", table: "Blocks")
    case .newDatabase: String(localized: "Database", table: "Blocks")
    case .database: String(localized: "View of a Database…", table: "Blocks")
    case .reusableBlock: String(localized: "Reusable Block…", table: "Blocks")
    case .condition: String(localized: "Condition…", table: "Blocks")
    case .mentionPage: String(localized: "Mention of a Page…", table: "Blocks")
    case .mentionDate: String(localized: "Date…", table: "Blocks")
    }
  }

  /// The kind of a block, for its handle and for VoiceOver.
  static func title(of block: Block?) -> String {
    guard let block else { return String(localized: "Block", table: "Blocks") }
    return block.type.known.map { title(of: $0, isToggleable: block.attributes.isToggleable) } ?? String(localized: "Newer Block", table: "Blocks")
  }

  static func title(of type: BlockType, isToggleable: Bool = false) -> String {
    switch type {
    case .paragraph: String(localized: "Text", table: "Blocks")
    case .heading1: isToggleable ? String(localized: "Toggle Heading 1", table: "Blocks") : String(localized: "Heading 1", table: "Blocks")
    case .heading2: isToggleable ? String(localized: "Toggle Heading 2", table: "Blocks") : String(localized: "Heading 2", table: "Blocks")
    case .heading3: isToggleable ? String(localized: "Toggle Heading 3", table: "Blocks") : String(localized: "Heading 3", table: "Blocks")
    case .bulleted: String(localized: "Bulleted List", table: "Blocks")
    case .numbered: String(localized: "Numbered List", table: "Blocks")
    case .todo: String(localized: "To-Do", table: "Blocks")
    case .toggle: String(localized: "Toggle", table: "Blocks")
    case .quote: String(localized: "Quote", table: "Blocks")
    case .callout: String(localized: "Callout", table: "Blocks")
    case .code: String(localized: "Code Block", table: "Blocks")
    case .divider: String(localized: "Divider", table: "Blocks")
    case .image: String(localized: "Image", table: "Blocks")
    case .file: String(localized: "File", table: "Blocks")
    case .bookmark: String(localized: "Web Bookmark", table: "Blocks")
    case .table: String(localized: "Table", table: "Blocks")
    case .tableRow: String(localized: "Table Row", table: "Blocks")
    case .columns: String(localized: "Columns", table: "Blocks")
    case .column: String(localized: "Column", table: "Blocks")
    case .pageLink: String(localized: "Link to Page", table: "Blocks")
    case .databaseView: String(localized: "View of a Database", table: "Blocks")
    case .synced: String(localized: "Reusable Block", table: "Blocks")
    case .conditional: String(localized: "Condition", table: "Blocks")
    case .contents: String(localized: "Table of Contents", table: "Blocks")
    }
  }

  static func title(of group: SlashCommand.Group) -> String {
    switch group {
    case .text: String(localized: "Basic blocks", table: "Blocks")
    case .media: String(localized: "Media", table: "Blocks")
    case .layout: String(localized: "Layout", table: "Blocks")
    case .pages: String(localized: "Pages and databases", table: "Blocks")
    case .inline: String(localized: "In the text", table: "Blocks")
    case .turnInto: String(localized: "Turn Into", table: "Blocks")
    }
  }

  static func systemImage(of command: SlashCommand) -> String {
    switch command.action {
    case .insert(let type, let isToggleable), .turnInto(let type, let isToggleable): systemImage(of: type, isToggleable: isToggleable)
    case .table: systemImage(of: .table)
    case .columns(2): "rectangle.split.2x1"
    case .columns: "rectangle.split.3x1"
    case .ask(let need): systemImage(of: need)
    }
  }

  static func systemImage(of need: SlashCommand.Need) -> String {
    switch need {
    case .image: systemImage(of: BlockType.image)
    case .file: systemImage(of: BlockType.file)
    case .bookmark: systemImage(of: BlockType.bookmark)
    case .newPage: "doc.badge.plus"
    case .page: systemImage(of: .pageLink)
    case .newDatabase: "tablecells.badge.ellipsis"
    case .database: systemImage(of: .databaseView)
    case .reusableBlock: systemImage(of: .synced)
    case .condition: systemImage(of: .conditional)
    case .mentionPage: "at"
    case .mentionDate: "calendar"
    }
  }

  static func systemImage(of type: BlockType, isToggleable: Bool = false) -> String {
    switch type {
    case .paragraph: "text.alignleft"
    case .heading1: isToggleable ? "chevron.right.square" : "textformat.size.larger"
    case .heading2: isToggleable ? "chevron.right.square" : "textformat.size"
    case .heading3: isToggleable ? "chevron.right.square" : "textformat.size.smaller"
    case .bulleted: "list.bullet"
    case .numbered: "list.number"
    case .todo: "checkmark.square"
    case .toggle: "list.triangle"
    case .quote: "text.quote"
    case .callout: "exclamationmark.bubble"
    case .code: "curlybraces"
    case .divider: "minus"
    case .image: "photo"
    case .file: "paperclip"
    case .bookmark: "bookmark"
    case .table, .tableRow: "tablecells"
    case .columns, .column: "rectangle.split.2x1"
    case .pageLink: "arrow.up.right.square"
    case .databaseView: "rectangle.on.rectangle"
    case .synced: "arrow.triangle.2.circlepath"
    case .conditional: "arrow.triangle.branch"
    case .contents: "list.bullet.rectangle"
    }
  }

  /// What an empty text shows. A plain line shows it only while it has the caret.
  static func placeholder(for block: Block, hasCaret: Bool) -> String? {
    switch block.type.known {
    case .paragraph: hasCaret ? String(localized: "Type “/” for blocks", table: "Blocks") : nil
    case .heading1, .heading2, .heading3: title(of: block.type.known ?? .heading1)
    case .bulleted, .numbered: String(localized: "List item", table: "Blocks")
    case .todo: String(localized: "Something to do", table: "Blocks")
    case .toggle: String(localized: "Toggle", table: "Blocks")
    case .quote: String(localized: "Quote", table: "Blocks")
    case .callout: String(localized: "Something to keep in mind", table: "Blocks")
    case .code: String(localized: "Code", table: "Blocks")
    default: nil
    }
  }
}
