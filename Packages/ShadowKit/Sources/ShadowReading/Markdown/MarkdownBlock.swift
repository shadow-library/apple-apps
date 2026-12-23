import Foundation

public enum ImageSource: Hashable, Sendable {
  case local(id: String)
  case remote(String)
  case missing(String)

  public var isRemote: Bool {
    guard case .remote = self else { return false }
    return true
  }
}

public struct ListItem: Hashable, Sendable {
  public let runs: [InlineRun]
  public let lists: [ListBlock]

  public init(_ runs: [InlineRun], lists: [ListBlock] = []) {
    self.runs = runs
    self.lists = lists
  }
}

public struct ListBlock: Hashable, Sendable {
  public let isOrdered: Bool
  public let start: Int
  public let items: [ListItem]

  public init(isOrdered: Bool, start: Int = 1, items: [ListItem]) {
    self.isOrdered = isOrdered
    self.start = start
    self.items = items
  }
}

public struct TableBlock: Hashable, Sendable {
  public enum Alignment: Hashable, Sendable {
    case natural
    case leading
    case center
    case trailing
  }

  public let alignments: [Alignment]
  public let header: [[InlineRun]]
  public let rows: [[[InlineRun]]]

  public init(alignments: [Alignment], header: [[InlineRun]], rows: [[[InlineRun]]]) {
    self.alignments = alignments
    self.header = header
    self.rows = rows
  }

  public var columnCount: Int { alignments.count }

  /// A stat panel often leaves its header cells blank, since Markdown requires the row.
  public var hasHeader: Bool { header.contains { !$0.plainText.allSatisfy(\.isWhitespace) } }

  public var visibleRows: [[[InlineRun]]] { hasHeader ? [header] + rows : rows }

  public static func plainText(of row: [[InlineRun]]) -> String { row.map(\.plainText).filter { !$0.isEmpty }.joined(separator: " ") }
}

public struct PanelBlock: Hashable, Sendable {
  public enum Kind: String, Hashable, Sendable, CaseIterable {
    case system
    case letter
    case chat
    case note
  }

  public let kind: Kind
  public let title: String?
  public let blocks: [Block]

  public init(kind: Kind, title: String? = nil, blocks: [Block]) {
    self.kind = kind
    self.title = title
    self.blocks = blocks
  }
}

public struct FootnoteBlock: Hashable, Sendable {
  public let number: Int
  public let runs: [InlineRun]

  public init(number: Int, runs: [InlineRun]) {
    self.number = number
    self.runs = runs
  }
}

public struct ImageBlock: Hashable, Sendable {
  public let source: ImageSource
  public let alt: String

  public init(source: ImageSource, alt: String) {
    self.source = source
    self.alt = alt
  }
}

public indirect enum Block: Hashable, Sendable {
  case heading(level: Int, runs: [InlineRun])
  case paragraph([InlineRun])
  case blockquote([Block])
  case list(ListBlock)
  case thematicBreak
  case image(ImageBlock)
  case codeBlock(language: String?, text: String)
  case table(TableBlock)
  case panel(PanelBlock)
  case footnote(FootnoteBlock)
}

extension Block {
  /// The texts a reading place, a bookmark or a search hit can name, in reading order: a list item, a table row and a panel's title are one each.
  public var paragraphTexts: [String] {
    switch self {
    case .heading(_, let runs), .paragraph(let runs): [runs.plainText]
    case .blockquote(let blocks): blocks.flatMap(\.paragraphTexts)
    case .list(let list): list.paragraphTexts
    case .table(let table): table.visibleRows.map(TableBlock.plainText)
    case .panel(let panel): (panel.title.map { [$0] } ?? []) + panel.blocks.flatMap(\.paragraphTexts)
    case .footnote(let footnote): [footnote.runs.plainText]
    case .thematicBreak, .image, .codeBlock: []
    }
  }

  var isFootnote: Bool {
    guard case .footnote = self else { return false }
    return true
  }

  public var images: [ImageBlock] {
    switch self {
    case .image(let image): [image]
    case .blockquote(let blocks): blocks.flatMap(\.images)
    case .panel(let panel): panel.blocks.flatMap(\.images)
    case .heading, .paragraph, .list, .thematicBreak, .codeBlock, .table, .footnote: []
    }
  }
}

extension ListBlock {
  public var paragraphTexts: [String] { items.flatMap { [$0.runs.plainText] + $0.lists.flatMap(\.paragraphTexts) } }
}

public indirect enum InlineRun: Hashable, Sendable {
  case text(String)
  case emphasis([InlineRun])
  case strong([InlineRun])
  case strikethrough([InlineRun])
  case code(String)
  case link([InlineRun], LinkTarget)
  case lineBreak
  case footnote(number: Int)
}

extension InlineRun {
  public var plainText: String {
    switch self {
    case .text(let text), .code(let text): text
    case .emphasis(let runs), .strong(let runs), .strikethrough(let runs), .link(let runs, _): runs.plainText
    case .lineBreak: "\n"
    case .footnote: ""
    }
  }
}

extension Array where Element == InlineRun {
  public var plainText: String { map(\.plainText).joined() }
}

public struct LinkTarget: Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case web
    case mail
    case refused(scheme: String)
  }

  public let destination: String
  public let kind: Kind

  public init(destination: String, kind: Kind) {
    self.destination = destination
    self.kind = kind
  }

  public var requiresConfirmation: Bool {
    switch kind {
    case .web, .mail: true
    case .refused: false
    }
  }

  public var isOpenable: Bool {
    guard case .refused = kind else { return true }
    return false
  }

  public var isRemote: Bool { kind == .web }

  public var url: URL? {
    guard isOpenable else { return nil }
    return URL(string: destination)
  }

  public static func classify(_ raw: String) -> LinkTarget {
    let destination = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let colon = destination.firstIndex(of: ":"), !destination[..<colon].contains(where: { "/?#".contains($0) }) else {
      return LinkTarget(destination: destination, kind: .refused(scheme: ""))
    }
    let scheme = destination[..<colon].lowercased()
    switch scheme {
    case "http", "https":
      guard URL(string: destination)?.host()?.isEmpty == false else { return LinkTarget(destination: destination, kind: .refused(scheme: scheme)) }
      return LinkTarget(destination: destination, kind: .web)
    case "mailto":
      return LinkTarget(destination: destination, kind: .mail)
    default:
      return LinkTarget(destination: destination, kind: .refused(scheme: scheme))
    }
  }
}
