import Foundation
import ShadowCore

extension FolioError.Code {
  /// The text is larger, or makes more blocks, than `MarkupLimits` allows. Nothing was read.
  public static let markupTooLarge: Self = "folio.markup.too_large"
  /// The bytes are no text in an encoding this build knows.
  public static let markupUnreadable: Self = "folio.markup.unreadable"
  /// The data is no copy of blocks, or one from a newer build.
  public static let clipboardUnreadable: Self = "folio.markup.clipboard_unreadable"
}

extension FolioError {
  static func markupTooLarge(_ found: Int, _ limit: Int, _ unit: String) -> FolioError {
    FolioError(.markupTooLarge, "The text has \(found) \(unit); at most \(limit) are read.")
  }
}

/// How much one text may hold. Deeper nesting than `depth` is never refused: what is inside is kept, at the deepest level there is.
public struct MarkupLimits: Hashable, Sendable {
  public static let depth = 32
  /// A picture written into the text as a `data:` address is offered to the resolver up to this many characters.
  public static let embeddedPicture = 16 << 20

  public var bytes: Int
  public var blocks: Int

  public init(bytes: Int = 32 << 20, blocks: Int = 200_000) {
    self.bytes = bytes
    self.blocks = blocks
  }

  func check(bytes count: Int) throws(FolioError) { if count > bytes { throw .markupTooLarge(count, bytes, "bytes") } }
  func check(blocks count: Int) throws(FolioError) { if count > blocks { throw .markupTooLarge(count, blocks, "blocks") } }
}

/// A named entry of a document's head: front matter in Markdown, a `meta` element or a row's property in HTML.
public struct MarkupField: Hashable, Sendable {
  public var name: String
  /// Several for a list, none for an entry without a value.
  public var values: [String]
  /// Whether it is a list, which one value alone does not tell: many programs take tags only from a list.
  public var isList: Bool

  public init(_ name: String, _ values: [String], isList: Bool = false) {
    self.name = name
    self.values = values
    self.isList = values.count > 1 || isList && !values.isEmpty
  }

  public init(_ name: String, _ value: String) {
    self.init(name, [value])
  }

  public var text: String { values.joined(separator: ", ") }
}

extension [MarkupField] {
  /// The first entry of a name, whatever its case.
  public subscript(name: String) -> MarkupField? { first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
}

/// What a reader asks about each address it meets, as it is written in the text with entities and escapes undone but percent codes kept. Both may be asked about one
/// address, `target` first.
public struct MarkupResolver: Sendable {
  /// The page, block or date a link or a `[[wiki link]]` means; nil keeps a link as it is and a wiki link as text.
  public var target: @Sendable (String) -> InlineTarget?
  /// The file an image or a file link means; nil makes an image a link to its address.
  public var file: @Sendable (String) -> FileReference?

  public init(target: @escaping @Sendable (String) -> InlineTarget? = { _ in nil }, file: @escaping @Sendable (String) -> FileReference? = { _ in nil }) {
    self.target = target
    self.file = file
  }
}

public struct MarkupLink: Hashable, Sendable {
  /// Percent-encoded, as it goes into the text; nil writes the title as words without a link.
  public var address: String?
  /// The page's title now; nil keeps the words the link has.
  public var title: String?

  public init(address: String? = nil, title: String? = nil) {
    self.address = address
    self.title = title
  }

  /// What a link that has no words of its own shows.
  var words: String { title ?? address.map { MarkupAddress.relative($0)?.path ?? $0 } ?? "" }
}

/// How a writer names what is outside the text. Every closure has a default that keeps the words and drops the link.
public struct MarkupLinks: Sendable {
  public var page: @Sendable (PageID, BlockID?) -> MarkupLink?
  public var file: @Sendable (FileReference) -> String?
  /// The words for a date; the second value is the label the date was written with.
  public var date: @Sendable (DateValue, String) -> String
  /// The blocks to write in place of one that shows something from elsewhere: a synced block or a database view. Nil writes a link to its page, or nothing.
  public var expansion: @Sendable (Block) -> [BlockBranch]?

  public init(
    page: @escaping @Sendable (PageID, BlockID?) -> MarkupLink? = { _, _ in nil }, file: @escaping @Sendable (FileReference) -> String? = { _ in nil },
    date: @escaping @Sendable (DateValue, String) -> String = { $1 }, expansion: @escaping @Sendable (Block) -> [BlockBranch]? = { _ in nil }
  ) {
    self.page = page
    self.file = file
    self.date = date
    self.expansion = expansion
  }
}

/// Addresses in files the owner did not write.
public enum MarkupAddress {
  /// Whether a link to the address may be kept. Scripts and embedded data are no addresses.
  public static func isAllowed(_ address: String) -> Bool {
    guard let scheme = scheme(of: address) else { return true }
    return !["javascript", "vbscript", "data", "livescript", "mocha"].contains(scheme)
  }

  /// The scheme in lowercase; nil for a relative address. Characters a browser skips are skipped, so that `java\nscript:` is seen for what it is.
  public static func scheme(of address: String) -> String? {
    var letters = [UInt8]()
    for byte in address.utf8 {
      switch byte {
      case 0...0x20: continue
      case UInt8(ascii: ":"): return letters.isEmpty ? nil : String(decoding: letters, as: UTF8.self).lowercased()
      case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"): letters.append(byte)
      case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "."):
        guard !letters.isEmpty else { return nil }
        letters.append(byte)
      default: return nil
      }
    }
    return nil
  }

  public static func isWeb(_ address: String) -> Bool { ["http", "https"].contains(scheme(of: address)) }

  /// The path of a relative address with its percent codes undone, and the part after `#`. A leading `./` is dropped; nil for an address with a scheme.
  public static func relative(_ address: String) -> (path: String, fragment: String?)? {
    guard scheme(of: address) == nil, !address.hasPrefix("//") else { return nil }
    let parts = address.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
    var path = parts.first ?? ""
    if let query = path.firstIndex(of: "?") { path = String(path[..<query]) }
    path = path.removingPercentEncoding ?? path
    while path.hasPrefix("./") { path.removeFirst(2) }
    return (path, parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : nil)
  }

  /// A relative path made fit for a link: everything but unreserved characters and `/` in percent codes.
  public static func encoded(path: String) -> String { path.addingPercentEncoding(withAllowedCharacters: unreserved) ?? path }

  private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")
}
