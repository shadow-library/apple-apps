import Foundation

/// Lists of pages and files in the cells of a table: `Plan (../Tasks/Plan%200123….md), Draft (…)` and `Page/a.png, Page/b.pdf`.
enum LinkedNames {
  /// Longer cells are texts.
  private static let longest = 100_000

  /// Nil when the text is anything but a list of names with the address of a page after each.
  static func pages(in text: String) -> [(title: String, address: String)]? {
    guard text.utf8.count <= longest, text.contains("(") else { return nil }
    var found = [(title: String, address: String)]()
    var rest = text[...]
    while !rest.isEmpty {
      var end: Substring.Index?
      var start = rest.startIndex
      while end == nil, let open = rest[start...].firstRange(of: " (") {
        let address = rest[open.upperBound...].prefix { !$0.isWhitespace }
        // The address may hold parentheses itself; the last one before a comma or the end closes it.
        let isLast = address.endIndex == rest.endIndex
        let closed = isLast && address.hasSuffix(")") ? address.dropLast() : address.hasSuffix("),") ? address.dropLast(2) : nil
        if let closed, isPage(String(closed)) {
          found.append((rest[..<open.lowerBound].trimmingCharacters(in: .whitespaces), String(closed)))
          end = address.endIndex
        } else {
          start = open.upperBound
        }
      }
      guard let end else { return nil }
      rest = rest[end...].drop(while: \.isWhitespace)
    }
    return found.isEmpty ? nil : found
  }

  private static func isPage(_ address: String) -> Bool {
    if NotionName.id(inAddress: address) != nil { return true }
    guard let path = MarkupAddress.relative(address)?.path, let kind = FileKind(name: ImportPath.name(of: path)) else { return false }
    return kind.isPage || kind == .table
  }

  /// The files a list names, and the addresses of others that are not there. Nil when it is any other text. A name may hold commas itself.
  static func files(in text: String, _ file: (String) -> FileReference?) -> (files: [FileReference], others: [String])? {
    guard text.utf8.count <= longest else { return nil }
    var files = [FileReference]()
    var others = [String]()
    let parts = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    var index = 0
    while index < parts.count {
      let longestName = min(parts.count, index + 8)
      let part = parts[index].trimmingCharacters(in: .whitespacesAndNewlines)
      var end = index + 1
      var found = part.isEmpty ? nil : file(part)
      while found == nil, !part.isEmpty, end < longestName {
        end += 1
        found = file(parts[index..<end].joined(separator: ",").trimmingCharacters(in: .whitespacesAndNewlines))
      }
      if let found { files.append(found) } else { end = index + 1 }
      if found == nil, !part.isEmpty {
        guard isFile(part) else { return nil }
        others.append(part)
      }
      index = end
    }
    return (files, others)
  }

  private static func isFile(_ address: String) -> Bool {
    if MarkupAddress.isWeb(address) { return true }
    guard let path = MarkupAddress.relative(address)?.path, let kind = FileKind(name: ImportPath.name(of: path)) else { return false }
    return kind.isAttachment
  }
}
