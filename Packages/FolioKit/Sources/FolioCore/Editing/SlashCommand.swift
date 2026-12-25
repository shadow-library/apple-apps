import Foundation

/// One entry of the block menu. The app names each by its id; the keywords are English words that also find it.
public struct SlashCommand: Hashable, Sendable, Identifiable {
  public enum Group: String, CaseIterable, Hashable, Sendable {
    case text
    case media
    case layout
    case pages
    case inline
    /// Changes the block the caret is in, whatever it holds.
    case turnInto = "turn_into"
  }

  public enum Action: Hashable, Sendable {
    case insert(BlockType, toggleable: Bool)
    case turnInto(BlockType, toggleable: Bool)
    case table
    case columns(Int)
    case ask(Need)
  }

  /// What only the app can bring: it shows its own picker and then calls `insertBlock` or `insertMention`.
  public enum Need: String, CaseIterable, Hashable, Sendable {
    case image
    case file
    case bookmark
    case newPage = "new_page"
    case page
    case newDatabase = "new_database"
    case database
    case reusableBlock = "reusable_block"
    /// The condition of a block that a template keeps only for some answers.
    case condition
    case mentionPage = "mention_page"
    case mentionDate = "mention_date"
  }

  public let id: String
  public let group: Group
  public let keywords: [String]
  public let action: Action

  init(_ id: String, _ group: Group, _ keywords: [String], _ action: Action) {
    self.id = id
    self.group = group
    self.keywords = keywords
    self.action = action
  }

  /// Every command, in the order of the menu.
  public static let all: [SlashCommand] =
    lines.map { SlashCommand($0.id, .text, $0.keywords, .insert($0.type, toggleable: $0.toggleable)) } + [
      SlashCommand("image", .media, ["image", "picture", "photo", "media"], .ask(.image)),
      SlashCommand("file", .media, ["file", "attachment", "pdf", "upload", "document"], .ask(.file)),
      SlashCommand("bookmark", .media, ["bookmark", "web", "link", "url", "embed"], .ask(.bookmark)),
      SlashCommand("divider", .layout, ["divider", "line", "separator", "rule", "---"], .insert(.divider, toggleable: false)),
      SlashCommand("table", .layout, ["table", "grid", "simple table", "cells"], .table),
      SlashCommand("columns_2", .layout, ["columns", "2 columns", "two columns", "side by side"], .columns(2)),
      SlashCommand("columns_3", .layout, ["columns", "3 columns", "three columns"], .columns(3)),
      SlashCommand("columns_4", .layout, ["columns", "4 columns", "four columns"], .columns(4)),
      SlashCommand("contents", .layout, ["table of contents", "contents", "toc", "outline"], .insert(.contents, toggleable: false)),
      SlashCommand("page", .pages, ["page", "new page", "subpage"], .ask(.newPage)),
      SlashCommand("page_link", .pages, ["link to page", "page link", "existing page"], .ask(.page)),
      SlashCommand("database", .pages, ["database", "new database", "inline database", "table view", "board", "calendar"], .ask(.newDatabase)),
      SlashCommand("database_view", .pages, ["linked view", "database view", "linked database"], .ask(.database)),
      SlashCommand("synced", .pages, ["reusable block", "synced block", "snippet"], .ask(.reusableBlock)),
      SlashCommand("conditional", .pages, ["condition", "conditional", "if", "template"], .ask(.condition)),
      SlashCommand("mention_page", .inline, ["mention", "mention page", "link"], .ask(.mentionPage)),
      SlashCommand("mention_date", .inline, ["date", "today", "tomorrow", "mention date", "reminder"], .ask(.mentionDate)),
    ] + lines.map { SlashCommand("turn_\($0.id)", .turnInto, ["turn into"] + $0.keywords, .turnInto($0.type, toggleable: $0.toggleable)) }

  private static let lines: [(id: String, type: BlockType, toggleable: Bool, keywords: [String])] = [
    ("paragraph", .paragraph, false, ["text", "paragraph", "plain"]),
    ("heading_1", .heading1, false, ["heading 1", "title", "h1", "#"]),
    ("heading_2", .heading2, false, ["heading 2", "subtitle", "h2", "##"]),
    ("heading_3", .heading3, false, ["heading 3", "h3", "###"]),
    ("bulleted", .bulleted, false, ["bulleted list", "bullet", "list", "unordered", "-"]),
    ("numbered", .numbered, false, ["numbered list", "list", "ordered", "1."]),
    ("todo", .todo, false, ["to-do list", "todo", "task", "checkbox", "checklist", "[]"]),
    ("toggle", .toggle, false, ["toggle list", "collapsible", "fold", "details", ">"]),
    ("toggle_heading_1", .heading1, true, ["toggle heading 1", "collapsible heading", "h1"]),
    ("toggle_heading_2", .heading2, true, ["toggle heading 2", "collapsible heading", "h2"]),
    ("toggle_heading_3", .heading3, true, ["toggle heading 3", "collapsible heading", "h3"]),
    ("quote", .quote, false, ["quote", "citation", "\""]),
    ("callout", .callout, false, ["callout", "note", "info", "warning", "highlight", "!"]),
    ("code", .code, false, ["code", "code block", "source", "snippet", "```"]),
  ]

  /// The commands a query finds, best first and otherwise in the order given. `name` is what the app calls a command, searched like its keywords.
  public static func matching(_ query: String, in commands: [SlashCommand] = all, name: (SlashCommand) -> String? = { _ in nil }) -> [SlashCommand] {
    let wanted = folded(query.trimmingCharacters(in: .whitespaces))
    guard !wanted.isEmpty else { return commands }
    let scored = commands.enumerated().compactMap { index, command in
      ((name(command).map { [$0] } ?? []) + command.keywords).compactMap { score(folded($0), wanted) }.min().map { (score: $0, index: index, command: command) }
    }
    return scored.sorted { ($0.score, $0.index) < ($1.score, $1.index) }.map(\.command)
  }

  private static func score(_ keyword: String, _ wanted: String) -> Int? {
    if keyword == wanted { return 0 }
    if keyword.hasPrefix(wanted) { return 1 }
    if keyword.contains(" " + wanted) { return 2 }
    if wanted.count > 1, keyword.contains(wanted) || keyword.filter({ !$0.isWhitespace }).hasPrefix(wanted) { return 3 }
    return nil
  }

  private static func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
}

public enum SlashResult: Hashable, Sendable {
  case done(EditorSelection)
  /// The trigger's text is gone and the caret is where the block or mention goes, once the app has it.
  case asks(SlashCommand.Need)
}

extension EditorState {
  /// Carries out a command of the menu: takes away what was typed to find it, then turns an empty paragraph into the block or puts the block after this one.
  @discardableResult
  public mutating func apply(_ command: SlashCommand) -> SlashResult? {
    guard case .text(let current) = selection else { return nil }
    let (made, selected) = (stepsMade, selection)
    if let trigger, trigger.kind == .command { replaceText(at: TextSelection(current.place, trigger.range), with: .empty) }
    let id = current.place.block
    if case .ask(let need) = command.action { return .asks(need) }
    let result: EditorSelection? =
      switch command.action {
      case .insert(let type, let toggleable): insertBlock(BlockBranch(line(type, toggleable: toggleable)))
      case .turnInto(let type, let toggleable): turnInto(type, toggleable: toggleable, [id]) ?? selection
      case .table: insertTable()
      case .columns(let count): insertColumns(count)
      case .ask: nil
      }
    joinSteps(stepsMade - made, before: selected)
    return result.map(SlashResult.done)
  }

  private func line(_ type: BlockType, toggleable: Bool) -> Block {
    var block = Block(id: newID(), type)
    if toggleable { block.attributes.isToggleable = true }
    return block
  }

  /// Makes one undo step of the newest ones.
  private mutating func joinSteps(_ count: Int, before selection: EditorSelection) {
    guard count > 1, past.count >= count, let last = past.last else { return }
    let patch = past.suffix(count).reduce(BlockPatch()) { $0.followed(by: $1.patch) }
    past.removeLast(count)
    past.append(EditStep(patch: patch, before: selection, after: last.after, mark: stepMark))
    stepsMade -= count - 1
  }
}
