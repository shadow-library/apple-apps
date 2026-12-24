import Foundation

/// The name of a file or folder in a Notion export: a title that may be cut short, and the page's id in 32 digits, with dashes between them or without.
struct NotionName: Hashable {
  let title: String
  /// Without dashes.
  let id: String?
  /// The table of all rows and columns, beside the one that holds what the view showed.
  let isWhole: Bool

  /// `stem` is a name without its extension.
  init(_ stem: String) {
    let isWhole = stem.hasSuffix("_all")
    if let (title, id) = Self.split(isWhole ? stem.dropLast(4) : stem[...]) {
      self.init(title: title, id: id, isWhole: isWhole)
    } else {
      self.init(title: stem, id: nil, isWhole: false)
    }
  }

  private init(title: String, id: String?, isWhole: Bool) {
    self.title = title
    self.id = id
    self.isWhole = isWhole
  }

  private static func split(_ stem: Substring) -> (title: String, id: String)? {
    for length in [32, 36] where stem.utf8.count >= length {
      let start = stem.utf8.index(stem.endIndex, offsetBy: -length)
      guard let id = id(stem[start...]) else { continue }
      let title = stem[..<start]
      // The id stands alone or after a space, or after a dash in an address.
      guard title.isEmpty || title.last == " " || title.last == "-" || title.last == "_" else { return nil }
      return (title.dropLast().trimmingCharacters(in: .whitespaces), id)
    }
    return nil
  }

  private static func id(_ text: Substring) -> String? {
    let bytes = Array(text.utf8)
    let dashes: Set<Int> = bytes.count == 36 ? [8, 13, 18, 23] : []
    for (index, byte) in bytes.enumerated() {
      guard dashes.contains(index) ? byte == UInt8(ascii: "-") : MarkupByte.isDigit(byte) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte) else { return nil }
    }
    return String(decoding: bytes.filter { $0 != UInt8(ascii: "-") }, as: UTF8.self)
  }

  /// The page an address on Notion's site names, and the address's fragment left aside.
  static func id(inAddress address: String) -> String? {
    guard MarkupAddress.isWeb(address), let parts = URLComponents(string: address), let host = parts.host?.lowercased() else { return nil }
    guard ["notion.so", "notion.site", "notion.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
    if let shown = parts.queryItems?.first(where: { $0.name == "p" })?.value, let id = id(shown[...]) { return id }
    return parts.path.split(separator: "/").last.flatMap { NotionName(String($0)).id }
  }
}
