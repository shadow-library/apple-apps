import FolioCore
import Foundation

/// The marks as the bars and menus show them.
nonisolated enum FormatMark: String, CaseIterable, Identifiable {
  case bold, italic, underline, strikethrough, code

  var id: Self { self }

  var marks: TextMarks {
    switch self {
    case .bold: .bold
    case .italic: .italic
    case .underline: .underline
    case .strikethrough: .strikethrough
    case .code: .code
    }
  }

  var title: LocalizedStringResource {
    switch self {
    case .bold: LocalizedStringResource("Bold", table: "TextBlock")
    case .italic: LocalizedStringResource("Italic", table: "TextBlock")
    case .underline: LocalizedStringResource("Underline", table: "TextBlock")
    case .strikethrough: LocalizedStringResource("Strikethrough", table: "TextBlock")
    case .code: LocalizedStringResource("Inline Code", table: "TextBlock")
    }
  }

  var systemImage: String {
    switch self {
    case .bold: "bold"
    case .italic: "italic"
    case .underline: "underline"
    case .strikethrough: "strikethrough"
    case .code: "chevron.left.forwardslash.chevron.right"
    }
  }
}

/// The kinds a block can be turned into from the bars.
nonisolated enum BlockKindChoice: String, CaseIterable, Identifiable {
  case text, heading1, heading2, heading3, todo, bulletedList, numberedList, toggle, quote, callout, codeBlock

  var id: Self { self }

  var command: EditorCommand {
    switch self {
    case .text: .text
    case .heading1: .heading1
    case .heading2: .heading2
    case .heading3: .heading3
    case .todo: .todo
    case .bulletedList: .bulletedList
    case .numberedList: .numberedList
    case .toggle: .toggle
    case .quote: .quote
    case .callout: .callout
    case .codeBlock: .codeBlock
    }
  }

  /// As in the slash menu.
  var look: SlashCommandLook? { SlashCommandLook(commandID) }

  private var commandID: String {
    switch self {
    case .text: "paragraph"
    case .heading1: "heading_1"
    case .heading2: "heading_2"
    case .heading3: "heading_3"
    case .todo: "todo"
    case .bulletedList: "bulleted"
    case .numberedList: "numbered"
    case .toggle: "toggle"
    case .quote: "quote"
    case .callout: "callout"
    case .codeBlock: "code"
    }
  }

  /// What the text itself knows of its block, for a page that says nothing more.
  func matches(_ role: BlockTextStyle.Role) -> Bool {
    switch (self, role) {
    case (.heading1, .heading(1)), (.heading2, .heading(2)), (.heading3, .heading(3)), (.quote, .quote), (.codeBlock, .code): true
    default: false
    }
  }
}
