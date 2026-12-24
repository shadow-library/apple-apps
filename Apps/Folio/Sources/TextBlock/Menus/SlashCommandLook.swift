import FolioCore
import Foundation

/// The words and signs of the block menu. `hint` is what can be typed at the start of a line for the same result.
nonisolated struct SlashCommandLook {
  let name: LocalizedStringResource
  let systemImage: String
  var hint: String?

  init?(_ id: String) {
    let id = id.hasPrefix("turn_") ? String(id.dropFirst("turn_".count)) : id
    guard let look = Self.looks[id] else { return nil }
    self = look
  }

  private init(_ name: LocalizedStringResource, _ systemImage: String, _ hint: String? = nil) {
    self.name = name
    self.systemImage = systemImage
    self.hint = hint
  }

  private static let looks: [String: SlashCommandLook] = [
    "paragraph": Self(LocalizedStringResource("Text", table: "TextBlock"), "text.alignleft"),
    "heading_1": Self(LocalizedStringResource("Heading 1", table: "TextBlock"), "textformat.size.larger", "#"),
    "heading_2": Self(LocalizedStringResource("Heading 2", table: "TextBlock"), "textformat.size", "##"),
    "heading_3": Self(LocalizedStringResource("Heading 3", table: "TextBlock"), "textformat.size.smaller", "###"),
    "bulleted": Self(LocalizedStringResource("Bulleted List", table: "TextBlock"), "list.bullet", "-"),
    "numbered": Self(LocalizedStringResource("Numbered List", table: "TextBlock"), "list.number", "1."),
    "todo": Self(LocalizedStringResource("To-Do", table: "TextBlock"), "checkmark.square", "[]"),
    "toggle": Self(LocalizedStringResource("Toggle", table: "TextBlock"), "list.triangle", ">"),
    "toggle_heading_1": Self(LocalizedStringResource("Toggle Heading 1", table: "TextBlock"), "chevron.right.square"),
    "toggle_heading_2": Self(LocalizedStringResource("Toggle Heading 2", table: "TextBlock"), "chevron.right.square"),
    "toggle_heading_3": Self(LocalizedStringResource("Toggle Heading 3", table: "TextBlock"), "chevron.right.square"),
    "quote": Self(LocalizedStringResource("Quote", table: "TextBlock"), "text.quote", "\""),
    "callout": Self(LocalizedStringResource("Callout", table: "TextBlock"), "exclamationmark.bubble", "!"),
    "code": Self(LocalizedStringResource("Code Block", table: "TextBlock"), "curlybraces", "```"),
    "image": Self(LocalizedStringResource("Image", table: "TextBlock"), "photo"),
    "file": Self(LocalizedStringResource("File", table: "TextBlock"), "paperclip"),
    "bookmark": Self(LocalizedStringResource("Web Bookmark", table: "TextBlock"), "bookmark"),
    "divider": Self(LocalizedStringResource("Divider", table: "TextBlock"), "minus", "---"),
    "table": Self(LocalizedStringResource("Table", table: "TextBlock"), "tablecells"),
    "columns_2": Self(LocalizedStringResource("2 Columns", table: "TextBlock"), "rectangle.split.2x1"),
    "columns_3": Self(LocalizedStringResource("3 Columns", table: "TextBlock"), "rectangle.split.3x1"),
    "columns_4": Self(LocalizedStringResource("4 Columns", table: "TextBlock"), "rectangle.split.3x1"),
    "contents": Self(LocalizedStringResource("Table of Contents", table: "TextBlock"), "list.bullet.rectangle"),
    "page": Self(LocalizedStringResource("Subpage", table: "TextBlock"), "doc.badge.plus"),
    "page_link": Self(LocalizedStringResource("Link to Page", table: "TextBlock"), "arrow.up.right.square"),
    "database": Self(LocalizedStringResource("Database", table: "TextBlock"), "tablecells.badge.ellipsis"),
    "database_view": Self(LocalizedStringResource("View of a Database", table: "TextBlock"), "rectangle.on.rectangle"),
    "synced": Self(LocalizedStringResource("Reusable Block", table: "TextBlock"), "arrow.triangle.2.circlepath"),
    "conditional": Self(LocalizedStringResource("Condition", table: "TextBlock"), "arrow.triangle.branch"),
    "mention_page": Self(LocalizedStringResource("Mention of a Page", table: "TextBlock"), "at", "@"),
    "mention_date": Self(LocalizedStringResource("Date", table: "TextBlock"), "calendar", "@today"),
  ]

  static func title(of group: SlashCommand.Group) -> LocalizedStringResource {
    switch group {
    case .text: LocalizedStringResource("Basic blocks", table: "TextBlock")
    case .media: LocalizedStringResource("Media", table: "TextBlock")
    case .layout: LocalizedStringResource("Layout", table: "TextBlock")
    case .pages: LocalizedStringResource("Pages and databases", table: "TextBlock")
    case .inline: LocalizedStringResource("In the text", table: "TextBlock")
    case .turnInto: LocalizedStringResource("Turn this block into", table: "TextBlock")
    }
  }
}
