import Foundation

/// The part of YAML that notes put at their top: names with one text, or a list of texts. A nested value is kept as the lines it is written in.
enum FrontMatter {
  private static let longest = 1 << 20

  /// Nil when the text does not start with `---`, a list of names and another `---`, so that a page starting with a divider stays one.
  static func read(_ bytes: [UInt8]) -> (fields: [MarkupField], end: Int)? {
    guard let first = line(at: 0, in: bytes), isFence(bytes[first.text]), bytes[0] == UInt8(ascii: "-") else { return nil }
    var lines = [String]()
    var next = first.next
    while let line = line(at: next, in: bytes), next < longest {
      next = line.next
      if isFence(bytes[line.text]) { return fields(lines[...]).map { ($0, next) } }
      lines.append(bytes.text(line.text))
    }
    return nil
  }

  private static func line(at start: Int, in bytes: [UInt8]) -> (text: Range<Int>, next: Int)? {
    guard start < bytes.count else { return nil }
    var end = start
    while end < bytes.count, bytes[end] != MarkupByte.newline { end += 1 }
    return (start..<end, end + 1 > bytes.count ? bytes.count : end + 1)
  }

  private static func isFence(_ line: ArraySlice<UInt8>) -> Bool {
    let line = line.reversed().drop(while: MarkupByte.isBlank)
    return line.elementsEqual("---".utf8) || line.elementsEqual("...".utf8)
  }

  private static func fields(_ lines: ArraySlice<String>) -> [MarkupField]? {
    var fields = [MarkupField]()
    var rest = lines
    while let line = rest.popFirst() {
      if line.allSatisfy(\.isWhitespace) || line.hasPrefix("#") { continue }
      guard let (name, value) = split(line) else { return nil }
      let block = rest.prefix { $0.allSatisfy(\.isWhitespace) || $0.first.map { " \t-".contains($0) } ?? false }
      rest = rest.dropFirst(block.count)
      fields.append(MarkupField(name, values(value, block)))
    }
    return fields.isEmpty ? nil : fields
  }

  private static func split(_ line: String) -> (name: String, value: String)? {
    guard let first = line.first, !" \t-[]{}|>*&!%@`".contains(first) else { return nil }
    if first == "\"" || first == "'", let end = line.dropFirst().firstIndex(of: first) {
      let after = line[line.index(after: end)...]
      return after.hasPrefix(":") ? (String(line[line.index(after: line.startIndex)..<end]), after.dropFirst().trimmingCharacters(in: .whitespaces)) : nil
    }
    var search = line.startIndex
    while let colon = line[search...].firstIndex(of: ":") {
      let next = line.index(after: colon)
      if next == line.endIndex || line[next].isWhitespace {
        let name = line[..<colon].trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name.utf8.count > 200 ? nil : (name, line[next...].trimmingCharacters(in: .whitespaces))
      }
      search = next
    }
    return nil
  }

  private static func values(_ value: String, _ block: ArraySlice<String>) -> [String] {
    let filled = block.filter { !$0.allSatisfy(\.isWhitespace) && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
    if let mark = value.first, mark == "|" || mark == ">", value.dropFirst().allSatisfy({ "+-0123456789".contains($0) }) {
      let margin = block.filter { !$0.allSatisfy(\.isWhitespace) }.map { $0.prefix(while: \.isWhitespace).count }.min() ?? 0
      let text = block.map { String($0.dropFirst(margin)) }.joined(separator: mark == "|" ? "\n" : " ")
      return [text.trimmingCharacters(in: .whitespacesAndNewlines)]
    }
    if value.hasPrefix("["), value.hasSuffix("]") { return items(String(value.dropFirst().dropLast())) }
    guard withoutComment(value).isEmpty else {
      return [scalar(filled.isEmpty ? value : ([value] + filled.map { $0.trimmingCharacters(in: .whitespaces) }).joined(separator: " "))]
    }
    guard !filled.isEmpty else { return [] }
    let entries = filled.map { $0.trimmingCharacters(in: .whitespaces) }
    if entries.allSatisfy({ $0 == "-" || $0.hasPrefix("- ") }) { return entries.map { scalar($0.dropFirst().trimmingCharacters(in: .whitespaces)) } }
    return [filled.joined(separator: "\n")]
  }

  /// A list in brackets, commas within quotation marks belonging to their text.
  private static func items(_ text: String) -> [String] {
    var items = [String]()
    var item = ""
    var quote: Character?
    var isEscaped = false
    for character in text {
      if let open = quote {
        item.append(character)
        if isEscaped { isEscaped = false } else if character == "\\", open == "\"" { isEscaped = true } else if character == open { quote = nil }
      } else if character == "," {
        items.append(item)
        item = ""
      } else {
        if character == "\"" || character == "'", item.allSatisfy(\.isWhitespace) { quote = character }
        item.append(character)
      }
    }
    if !item.allSatisfy(\.isWhitespace) || !items.isEmpty { items.append(item) }
    return items.map { scalar($0.trimmingCharacters(in: .whitespaces)) }
  }

  private static func withoutComment(_ text: String) -> String {
    if text.hasPrefix("#") { return "" }
    return text.range(of: " #").map { text[..<$0.lowerBound].trimmingCharacters(in: .whitespaces) } ?? text
  }

  private static func scalar(_ text: String) -> String {
    if text.count >= 2, text.hasPrefix("'"), text.hasSuffix("'") { return String(text.dropFirst().dropLast()).replacing("''", with: "'") }
    guard text.hasPrefix("\"") else { return withoutComment(text) }
    var result = ""
    var isEscaped = false
    for character in text.dropFirst() {
      if isEscaped {
        isEscaped = false
        result.append(character == "n" ? "\n" : character == "t" ? "\t" : character)
      } else if character == "\\" {
        isEscaped = true
      } else if character == "\"" {
        break
      } else {
        result.append(character)
      }
    }
    return result
  }

  static func text(of fields: [MarkupField]) -> String {
    var lines = ["---"]
    for field in fields {
      let name = quoted(field.name, isName: true)
      switch field.values.count {
      case 0: lines.append(name + ":")
      case 1: lines.append(name + ": " + quoted(field.values[0]))
      default: lines += [name + ":"] + field.values.map { "  - " + quoted($0) }
      }
    }
    return (lines + ["---"]).joined(separator: "\n") + "\n"
  }

  /// A text as YAML reads it back: bare when that is plain, else in quotation marks.
  private static func quoted(_ text: String, isName: Bool = false) -> String {
    let isBare =
      !text.isEmpty && text == text.trimmingCharacters(in: .whitespaces) && !text.contains(where: \.isNewline) && !text.contains(": ") && !text.contains(" #")
      && !text.hasSuffix(":") && !text.contains("\t") && text.unicodeScalars.first.map { !"[]{}&*!|>'\"%@`#,?:-=~".unicodeScalars.contains($0) } ?? false
      && !(isName && text.contains(":"))
    guard !isBare else { return text }
    let escaped = text.withPlainBreaks.replacingSigns { byte in
      switch byte {
      case MarkupByte.backslash: "\\\\"
      case UInt8(ascii: "\""): "\\\""
      case MarkupByte.newline: "\\n"
      case MarkupByte.tab: "\\t"
      default: nil
      }
    }
    return "\"" + escaped + "\""
  }
}
