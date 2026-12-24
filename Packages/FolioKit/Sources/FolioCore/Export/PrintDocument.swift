import Foundation
import ShadowCore
import ShadowSync

/// An export as it is drawn: everything resolved to words, numbers, links and files, in reading order, so that a renderer only has to lay it out.
public struct PrintDocument: Sendable, Equatable {
  public let title: String
  /// Such as `en`, for hyphenation and for screen readers.
  public let language: String?
  /// Each before the pages inside it. A page starts a sheet of its own.
  public let pages: [PrintPage]
  /// The pages, when there are several, and every heading, in reading order: for a table of contents and the outline of the file.
  public let contents: [PrintEntry]
  /// The pictures the document draws, each once: covers, icons and images.
  public let pictures: [FileReference]
  public let warnings: [ExportWarning]
}

/// Where the pictures of a document are on this device.
public struct PrintPictures: Sendable, Equatable {
  public let urls: [BlobID: URL]
  /// Drawn as their name.
  public let missing: [MissingAttachment]
}

public struct PrintPage: Sendable, Equatable, Identifiable {
  public struct Property: Sendable, Equatable {
    public let name: String
    public let value: PrintText
  }

  public let id: PageID
  public let title: String
  /// How many pages of the document it is inside.
  public let depth: Int
  // What follows is empty when the export leaves the properties out.
  public let icon: PageIcon?
  public let cover: PageCover?
  public let summary: String
  public let tags: [TagRecord]
  /// A row's values, those that are empty left out.
  public let properties: [Property]
  /// When it was made and last changed, in the owner's language.
  public let created: String
  public let edited: String
  public let font: PageFont
  public let usesSmallText: Bool
  public let blocks: [PrintBlock]
}

public enum PrintPlace: Hashable, Sendable {
  case page(PageID)
  /// The block with this anchor.
  case block(BlockID)
}

public struct PrintEntry: Hashable, Sendable, Identifiable {
  public let title: String
  /// How far to set it in; levels that are skipped take no room.
  public let depth: Int
  public let isPage: Bool
  public let place: PrintPlace

  public var id: PrintPlace { place }
}

public enum PrintLink: Hashable, Sendable {
  /// An address with a scheme, never one that runs something.
  case address(String)
  /// A place in the document, which there always is.
  case place(PrintPlace)
}

/// Text with its styles. Names of pages and dates are already the words to draw.
public struct PrintText: Hashable, Sendable {
  public struct Span: Hashable, Sendable {
    public let text: String
    public let marks: TextMarks
    public let color: FolioColor?
    public let highlight: FolioColor?
    public let link: PrintLink?
  }

  public static let empty = PrintText(spans: [])

  public let spans: [Span]

  public var plain: String { spans.map(\.text).joined() }
  public var isEmpty: Bool { spans.isEmpty }
}

public struct PrintTable: Sendable, Equatable {
  public struct Column: Hashable, Sendable {
    /// In points as on screen; nil takes a share of what is left. A renderer scales them all when they do not fit.
    public let width: Int?
    /// Set to the end of the column, so that digits stand below one another.
    public let isNumber: Bool
  }

  public let columns: [Column]
  /// Drawn again at the top of every sheet the table goes on to.
  public let header: [PrintText]?
  /// Whether the first cell of each row names the row.
  public let hasHeaderColumn: Bool
  /// Each with one cell for each column.
  public let rows: [[PrintText]]
  public let caption: PrintText
  /// Says that there are more rows than the table shows.
  public let note: String?
}

public struct PrintColumn: Sendable, Equatable {
  /// Its share of the width in thousandths; all of a row's together are 1000.
  public let share: Int
  public let blocks: [PrintBlock]
}

public struct PrintBlock: Sendable, Equatable, Identifiable {
  public enum Marker: Hashable, Sendable {
    /// `level` counts the bulleted lists around it, for another sign on each.
    case bullet(level: Int)
    /// Such as `1`, `a` or `iv`, by how deep the list is nested.
    case number(String)
    case checkbox(isOn: Bool)
    /// Drawn open, with what is in it below.
    case toggle
  }

  public enum Content: Sendable, Equatable {
    case paragraph(PrintText)
    /// `level` is 1 to 3.
    case heading(PrintText, level: Int)
    case item(PrintText, Marker)
    /// A quote and a callout hold what is nested in them, so that one bar or box goes around all of it.
    case quote(PrintText, [PrintBlock])
    case callout(PrintText, icon: PageIcon?, color: FolioColor?, [PrintBlock])
    case code(String, language: String?, caption: PrintText)
    case divider
    /// `width` is in thousandths of the room there is; nil fills it, as far as the picture has the pixels. A narrower one stands where `alignment` says.
    case picture(FileReference, width: Int?, alignment: BlockAlignment, caption: PrintText, link: PrintLink?)
    case file(FileReference, caption: PrintText)
    case bookmark(url: String, title: String, summary: String, caption: PrintText)
    /// A link to a page on a line of its own; without a link when the page is not in the document.
    case pageLink(title: String, icon: PageIcon?, link: PrintLink?)
    case table(PrintTable)
    case columns([PrintColumn])
    case contents([PrintEntry])
  }

  /// Its number in the document, the same whenever the document is made from the same pages.
  public let id: Int
  /// What a `PrintPlace` leads to; nil where the same block has been shown before.
  public let anchor: BlockID?
  /// How many steps it is set in, within what holds it.
  public let indent: Int
  /// The color of its text.
  public let color: FolioColor?
  /// Must not be the last on a sheet: what follows belongs to it.
  public let keepsWithNext: Bool
  public let content: Content
}
