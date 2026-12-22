import Foundation

public enum CJK {
  public static let noLineStart: Set<Character> = Set("。、，．：；！？）］｝」』】〕〉》〗〙〛・…‥ーゝゞ々”’,.:;!?)]}%")

  public static func columns(_ character: Character) -> Int {
    if isWide(character) { return 2 }
    return character.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) ? 2 : 1
  }

  public static func columns(_ text: String) -> Int {
    text.reduce(0) { $0 + columns($1) }
  }

  public static func isWide(_ character: Character) -> Bool {
    character.unicodeScalars.contains(where: isWide)
  }

  static func isWide(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x1100...0x11FF, 0x2E80...0x303F, 0x3040...0x30FF, 0x3100...0x312F, 0x3130...0x318F, 0x31F0...0x31FF, 0x3200...0x4DBF, 0x4E00...0x9FFF, 0xA960...0xA97F,
      0xAC00...0xD7FF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF01...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFF:
      true
    default: false
    }
  }
}

struct Fence {
  let marker: Character
  let length: Int
  let language: String?
  let title: String?

  func closes(_ text: String) -> Bool {
    let run = text.prefix(while: { $0 == marker })
    return run.count >= length && text.dropFirst(run.count).allSatisfy(\.isWhitespace)
  }
}

struct ListMarker {
  let isOrdered: Bool
  let number: Int
  let content: String

  var interruptsParagraph: Bool { !isOrdered || number == 1 }
}

extension BlockParser {
  static func fence(_ text: String) -> Fence? {
    guard let marker = text.first, marker == "`" || marker == "~" else { return nil }
    let run = text.prefix(while: { $0 == marker })
    guard run.count >= 3 else { return nil }
    let info = text.dropFirst(run.count).trimmingCharacters(in: .whitespaces)
    guard marker != "`" || !info.contains("`") else { return nil }
    let words = info.split(maxSplits: 1, whereSeparator: \.isWhitespace)
    let title = words.dropFirst().first?.trimmingCharacters(in: .whitespaces)
    return Fence(marker: marker, length: run.count, language: words.first.map(String.init), title: title)
  }

  static func isThematicBreak(_ text: String) -> Bool {
    guard let marker = text.first, marker == "*" || marker == "-" || marker == "_" else { return false }
    var count = 0
    for character in text {
      if character == marker {
        count += 1
      } else if character != " " && character != "\t" {
        return false
      }
    }
    return count >= 3
  }

  static func heading(_ text: String) -> (level: Int, content: String)? {
    let hashes = text.prefix(while: { $0 == "#" })
    guard (1...maxHeadingLevel).contains(hashes.count) else { return nil }
    let rest = text.dropFirst(hashes.count)
    guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
    var content = rest.trimmingCharacters(in: .whitespaces)
    let closing = content.reversed().prefix(while: { $0 == "#" }).count
    if closing > 0 {
      let before = content.dropLast(closing)
      if before.isEmpty || before.last == " " || before.last == "\t" { content = before.trimmingCharacters(in: .whitespaces) }
    }
    return (hashes.count, content)
  }

  static func listMarker(_ text: String) -> ListMarker? {
    guard let first = text.first else { return nil }
    if first == "-" || first == "*" || first == "+" {
      let rest = text.dropFirst()
      guard rest.first == " " || rest.first == "\t" else { return nil }
      let content = rest.trimmingCharacters(in: .whitespaces)
      return content.isEmpty ? nil : ListMarker(isOrdered: false, number: 1, content: content)
    }
    let digits = text.prefix(while: { $0.isASCII && $0.isNumber })
    guard (1...maxListNumberDigits).contains(digits.count), let number = Int(digits) else { return nil }
    let rest = text.dropFirst(digits.count)
    guard rest.first == "." || rest.first == ")" else { return nil }
    let afterMarker = rest.dropFirst()
    guard afterMarker.first == " " || afterMarker.first == "\t" else { return nil }
    let content = afterMarker.trimmingCharacters(in: .whitespaces)
    return content.isEmpty ? nil : ListMarker(isOrdered: true, number: number, content: content)
  }

  static func indent(_ line: String) -> Int {
    var columns = 0
    for character in line {
      guard character == " " || character == "\t" else { break }
      columns += character == "\t" ? 4 : 1
    }
    return columns
  }

  static func footnoteDefinition(_ line: String) -> (label: String, content: String)? {
    guard indent(line) <= 3 else { return nil }
    let text = stripIndent(line)
    guard text.hasPrefix("[^"), let close = text.firstIndex(of: "]") else { return nil }
    let label = text[text.index(text.startIndex, offsetBy: 2)..<close]
    let rest = text[text.index(after: close)...]
    guard (1...maxFootnoteLabel).contains(label.count), !label.contains(where: \.isWhitespace), rest.first == ":" else { return nil }
    return (String(label), rest.dropFirst().trimmingCharacters(in: .whitespaces))
  }

  static func footnoteNumbers(in lines: [String]) -> [String: Int] {
    var numbers = [String: Int]()
    var open: Fence?
    for line in lines {
      let text = stripIndent(line)
      if let fence = open {
        if fence.closes(text) { open = nil }
      } else if let fence = fence(text) {
        open = fence
      } else if let definition = footnoteDefinition(line), numbers[definition.label] == nil {
        numbers[definition.label] = numbers.count + 1
      }
    }
    return numbers
  }

  static func interruptsParagraph(_ text: String) -> Bool {
    if fence(text) != nil || isThematicBreak(text) || heading(text) != nil || text.hasPrefix(">") { return true }
    return listMarker(text) != nil
  }
}
