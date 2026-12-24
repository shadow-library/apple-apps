import Foundation

/// The lines a Notion export puts under the title of a database's row: `Property: value`, a blank line after the last.
enum NotionPage {
  /// The text without those lines, and the values by column. Only names the database has are taken, so that a page that starts with `Note: …` keeps its words.
  static func split(_ text: String, columns: [String]) -> (text: String, values: [(column: String, text: String)]) {
    let text = text.withPlainBreaks
    var rest = text[...]
    var title = ""
    dropBlankLines(&rest)
    if rest.hasPrefix("# ") {
      title = String(takeLine(&rest))
      dropBlankLines(&rest)
    }
    // The longest name first, since one may begin like another.
    let names = columns.filter { !$0.isEmpty }.sorted { ($1.utf8.count, $0) < ($0.utf8.count, $1) }
    var values = [(column: String, text: String)]()
    var body = rest
    while !body.isEmpty {
      let line = takeLine(&body)
      if line.allSatisfy(\.isWhitespace) { break }
      if let name = names.first(where: { line.hasPrefix($0 + ":") }) {
        values.append((name, line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)))
      } else if values.isEmpty {
        return (text, [])
      } else {
        values[values.count - 1].text += "\n" + line
      }
    }
    guard !values.isEmpty else { return (text, []) }
    return ((title.isEmpty ? "" : title + "\n\n") + body, values)
  }

  private static func takeLine(_ rest: inout Substring) -> Substring {
    let end = rest.firstIndex(of: "\n") ?? rest.endIndex
    let line = rest[..<end]
    rest = end == rest.endIndex ? rest[end...] : rest[rest.index(after: end)...]
    return line
  }

  private static func dropBlankLines(_ rest: inout Substring) {
    while !rest.isEmpty {
      var next = rest
      guard takeLine(&next).allSatisfy(\.isWhitespace) else { return }
      rest = next
    }
  }
}
