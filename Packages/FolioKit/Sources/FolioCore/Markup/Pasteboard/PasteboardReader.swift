import Foundation
import ShadowCore

/// What a program put on the pasteboard, each kind when it is there.
public struct PasteboardItems: Sendable {
  /// Data of the type `BlockClipboard.format`.
  public var blocks: Data?
  public var html: Data?
  /// Text that is said to be Markdown.
  public var markdown: String?
  public var text: String?
  public var url: String?
  /// The name that came with the address.
  public var urlTitle: String?

  public init(blocks: Data? = nil, html: Data? = nil, markdown: String? = nil, text: String? = nil, url: String? = nil, urlTitle: String? = nil) {
    self.blocks = blocks
    self.html = html
    self.markdown = markdown
    self.text = text
    self.url = url
    self.urlTitle = urlTitle
  }
}

public struct PasteboardContent: Hashable, Sendable {
  /// What it was read from.
  public enum Source: Hashable, Sendable {
    case blocks
    case html
    case markdown
    case grid
    case link
    case text
  }

  public var source: Source
  /// Never empty.
  public var branches: [BlockBranch]
  /// The rows, when there is nothing but one table: for pasting into the cells of a table or a database.
  public var grid: [[RichText]]?
  /// The address, when there is nothing but one link: over selected words it makes them a link.
  public var link: String?
}

public enum PasteboardReader {
  public struct Options: Sendable {
    /// Takes only the text, every line as it is, for a paste without any style.
    public var isPlain = false
    public var resolver = MarkupResolver()
    public var limits = MarkupLimits()
    public var makeID: @Sendable () -> UUID = { UUID.v7() }

    public init() {}
  }

  /// The kind that says most, or nil when there is nothing to read. A kind that cannot be read gives way to the next; only when none can is its error thrown.
  public static func read(_ items: PasteboardItems, options: Options = Options()) throws(FolioError) -> PasteboardContent? {
    var failure: FolioError?
    let sources: [PasteboardContent.Source] = options.isPlain ? [.text] : [.blocks, .html, .markdown, .link, .text]
    for source in sources { do { if let content = try read(source, items, options), !content.branches.isEmpty { return content } } catch { failure = failure ?? error } }
    if let failure { throw failure }
    return nil
  }

  private static func read(_ source: PasteboardContent.Source, _ items: PasteboardItems, _ options: Options) throws(FolioError) -> PasteboardContent? {
    switch source {
    case .blocks: try blocks(items, options)
    case .html: try html(items, options)
    case .markdown: try markdown(items, options)
    case .link: try link(items, options)
    case .grid, .text: try text(items, options)
    }
  }

  private static func blocks(_ items: PasteboardItems, _ options: Options) throws(FolioError) -> PasteboardContent? {
    guard let data = items.blocks else { return nil }
    return content(.blocks, try BlockClipboard.branches(in: data, limits: options.limits))
  }

  private static func html(_ items: PasteboardItems, _ options: Options) throws(FolioError) -> PasteboardContent? {
    guard let data = items.html else { return nil }
    try options.limits.check(bytes: data.count)
    let html = try MarkupText.decode(data)
    let text = items.text ?? ""
    if isFromCodeEditor(html), !text.isEmpty {
      let code = text.withPlainBreaks
      // One line goes into the text at the caret; more are a piece of code.
      guard !looksLikeMarkdown(text), code.utf8.contains(MarkupByte.newline) else { return nil }
      return content(.html, [BlockBranch(maker(options).block(.code, RichText(code.utf8.last == MarkupByte.newline ? String(code.dropLast()) : code)))])
    }
    var reading = HTMLReader.Options()
    reading.resolver = options.resolver
    reading.limits = options.limits
    reading.makeID = options.makeID
    let branches = try HTMLReader.read(html, options: reading).branches
    // Markup shown as it is typed, in a chat or an editor, comes as HTML that says nothing about it.
    if branches.allSatisfy(isUnstyled), looksLikeMarkdown(text) { return nil }
    return content(.html, branches)
  }

  private static func markdown(_ items: PasteboardItems, _ options: Options) throws(FolioError) -> PasteboardContent? {
    guard let text = items.markdown ?? items.text.flatMap({ looksLikeMarkdown($0) ? $0 : nil }) else { return nil }
    var reading = MarkdownReader.Options()
    reading.readsFrontMatter = false
    reading.keepsLineBreaks = true
    reading.resolver = options.resolver
    reading.limits = options.limits
    reading.makeID = options.makeID
    return content(.markdown, try MarkdownReader.read(text, options: reading).branches)
  }

  private static func link(_ items: PasteboardItems, _ options: Options) throws(FolioError) -> PasteboardContent? {
    let words = items.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard let address = [items.url ?? "", words].first(where: isLink),
      words.isEmpty || words == address || words == items.urlTitle || !isLink(words) && items.url != nil && !words.contains(where: \.isNewline)
    else {
      return nil
    }
    let title = [items.urlTitle ?? "", words].first { !$0.isEmpty } ?? address
    return content(.link, [BlockBranch(maker(options).block(.paragraph, RichText(title, InlineStyle(target: .url(address)))))])
  }

  private static func text(_ items: PasteboardItems, _ options: Options) throws(FolioError) -> PasteboardContent? {
    guard let text = items.text ?? items.markdown ?? items.url, !text.isEmpty else { return nil }
    try options.limits.check(bytes: text.utf8.count)
    let grid = CSVReader.grid(in: text)?.map { $0.map { RichText($0) } }
    if let grid, !options.isPlain { return content(.grid, [maker(options).table(grid, hasHeaderRow: false)]) }
    var reading = PlainTextReader.Options()
    reading.readsLists = !options.isPlain
    reading.limits = options.limits
    reading.makeID = options.makeID
    var result = content(.text, try PlainTextReader.read(text, options: reading))
    result.grid = grid
    return result
  }

  private static func maker(_ options: Options) -> BlockMaker { BlockMaker(resolver: options.resolver, makeID: options.makeID) }

  private static func content(_ source: PasteboardContent.Source, _ branches: [BlockBranch]) -> PasteboardContent {
    var content = PasteboardContent(source: source, branches: branches)
    guard let only = branches.first, branches.count == 1 else { return content }
    if only.block.type == .table {
      let columns = only.block.attributes.tableColumns.map(\.id)
      content.grid = only.children.map { row in columns.map { row.block.attributes.cells[$0] ?? .empty } }
    }
    let targets = Set(only.block.text.spans.map(\.style.target))
    if only.block.type == .paragraph, only.children.isEmpty, targets.count == 1, case .url(let address)?? = targets.first { content.link = address }
    return content
  }

  private static func isLink(_ text: String) -> Bool {
    guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return false }
    return MarkupAddress.isWeb(text) ? text.contains("://") : MarkupAddress.scheme(of: text) == "mailto"
  }

  private static func isUnstyled(_ branch: BlockBranch) -> Bool {
    branch.block.type == .paragraph && branch.children.isEmpty && branch.block.text.spans.allSatisfy { $0.style.marks.isEmpty && $0.style.target == nil }
  }

  /// Whether the HTML is a code editor's window, colored letters in lines of their own, rather than code on a page.
  private static func isFromCodeEditor(_ html: String) -> Bool {
    let head = String(decoding: html.utf8.prefix(2048), as: UTF8.self).lowercased()
    return head.contains("white-space: pre") && ["monospace", "menlo", "monaco", "consolas", "courier"].contains(where: head.contains) && !head.contains("<pre")
      && !head.contains("<code")
  }

  /// Whether text has signs that would hardly stand there if it were no Markdown. Lists alone are not asked for: they are read from plain text as well.
  static func looksLikeMarkdown(_ text: String) -> Bool {
    let lines = String(decoding: text.utf8.prefix(1 << 16), as: UTF8.self).withPlainBreaks.split(separator: "\n", maxSplits: 1000, omittingEmptySubsequences: false).prefix(1000)
    var kinds = Set<String>()
    var isInCode = false
    for (index, line) in lines.enumerated() {
      let words = line.drop { $0 == " " }
      if words.hasPrefix("```") {
        if isInCode { return true }
        isInCode = true
      }
      guard !isInCode else { continue }
      if words.hasPrefix("#"), words.prefixMatch(of: /#{1,6} +[^\s#]/) != nil {
        // In scripts and settings one such sign starts a remark, which stands right above what it is about.
        let next = index + 1 < lines.count ? lines[index + 1] : ""
        if words.hasPrefix("##") || next.allSatisfy(\.isWhitespace) { return true }
      }
      if index > 0, words.contains("-"), lines[index - 1].contains("|"), words.wholeMatch(of: /\|? *:?-+:? *(\| *:?-+:? *)+\|? */) != nil { return true }
      if words.contains("]("), words.firstMatch(of: /\[[^\]\n]+\]\((https?:|mailto:|#|\/|\.)[^)\s]*/) != nil { return true }
      if words.contains("**"), words.firstMatch(of: /(^|[\s(>"_:-])\*\*[^\s*]([^*]*[^\s*])?\*\*($|[^\w*])/) != nil { return true }
      if words.prefixMatch(of: /([-*+]|[0-9]{1,3}[.)]) +\S/) != nil { kinds.insert("list") }
      if words.hasPrefix("> ") { kinds.insert("quote") }
      if words.contains("`"), words.firstMatch(of: /(^|[\s(])`[^`\s][^`]*`/) != nil { kinds.insert("code") }
      if words.contains("_") || words.contains("*"), words.firstMatch(of: /(^|[\s(])([*_])[^\s*_]([^*_]*[^\s*_])?\2($|[\s.,;:!?)])/) != nil { kinds.insert("emphasis") }
    }
    return kinds.count > 1
  }
}
