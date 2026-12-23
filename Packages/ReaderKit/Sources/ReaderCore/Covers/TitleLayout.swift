import Foundation
import ShadowReading

public struct TitleLayout: Hashable, Sendable {
  public static let scaleSteps: [Double] = [1.0, 0.86, 0.74, 0.64]
  public static let maxLines = 4
  public static let ellipsis = "…"

  public let lines: [String]
  public let scale: Double
  public let isTruncated: Bool
  public let isVertical: Bool

  public init(lines: [String], scale: Double, isTruncated: Bool, isVertical: Bool = false) {
    self.lines = lines
    self.scale = scale
    self.isTruncated = isTruncated
    self.isVertical = isVertical
  }

  public static func fit(_ title: String, maxLinesPerLayout: Int, maxCharactersPerLine: Int) -> TitleLayout {
    let tokens = tokens(of: title)
    guard !tokens.isEmpty else { return TitleLayout(lines: [], scale: scaleSteps[0], isTruncated: false) }
    let allowedLines = min(max(1, maxLinesPerLayout), maxLines)
    let baseWidth = max(1, maxCharactersPerLine)
    for scale in scaleSteps.dropLast() {
      let width = Int((Double(baseWidth) / scale).rounded(.down))
      guard let lines = wrap(tokens, width: width, splitsLongWords: false, limit: allowedLines), lines.count <= allowedLines else { continue }
      return TitleLayout(lines: lines, scale: scale, isTruncated: false)
    }
    let scale = scaleSteps[scaleSteps.count - 1]
    let width = Int((Double(baseWidth) / scale).rounded(.down))
    let lines = wrap(tokens, width: width, splitsLongWords: true, limit: allowedLines) ?? []
    guard lines.count > allowedLines else { return TitleLayout(lines: lines, scale: scale, isTruncated: false) }
    var kept = Array(lines.prefix(allowedLines))
    kept[kept.count - 1] = truncated(kept[kept.count - 1], width: width)
    return TitleLayout(lines: kept, scale: scale, isTruncated: true)
  }

  private struct Token {
    let text: String
    let spaceBefore: Bool
  }

  private static func tokens(of title: String) -> [Token] {
    var tokens = [Token]()
    var word = ""
    var spaceBefore = false
    var pendingSpace = false

    func flush() {
      guard !word.isEmpty else { return }
      tokens.append(Token(text: word, spaceBefore: spaceBefore))
      word = ""
    }

    for character in title {
      if character.isWhitespace {
        flush()
        pendingSpace = !tokens.isEmpty
      } else if CJK.isWide(character) {
        flush()
        tokens.append(Token(text: String(character), spaceBefore: pendingSpace))
        pendingSpace = false
      } else {
        if word.isEmpty { spaceBefore = pendingSpace }
        pendingSpace = false
        word.append(character)
      }
    }
    flush()
    return tokens
  }

  private static let hangAllowance = 2

  private static func wrap(_ tokens: [Token], width: Int, splitsLongWords: Bool, limit: Int) -> [String]? {
    var lines = [String]()
    var line = ""
    var used = 0

    for token in tokens {
      let size = CJK.columns(token.text)
      var pieces = [(text: token.text, size: size)]
      if size > width {
        guard splitsLongWords else { return nil }
        pieces = chunks(token.text, columns: width)
      }
      for (offset, piece) in pieces.enumerated() {
        var gap = offset == 0 && token.spaceBefore && used > 0 ? 1 : 0
        if used > 0, used + gap + piece.size > width {
          let isNoStart = piece.text.count == 1 && piece.text.first.map(CJK.noLineStart.contains) == true
          let hangs = isNoStart && used + piece.size <= width + hangAllowance
          if !hangs {
            lines.append(line)
            if lines.count > limit { return lines }
            line = ""
            used = 0
            gap = 0
          }
        }
        if gap == 1 { line += " " }
        line += piece.text
        used += gap + piece.size
      }
    }
    if used > 0 { lines.append(line) }
    return lines
  }

  private static func chunks(_ word: String, columns: Int) -> [(text: String, size: Int)] {
    var result = [(text: String, size: Int)]()
    var piece = ""
    var size = 0
    for character in word {
      let next = CJK.columns(character)
      if size > 0, size + next > columns {
        result.append((piece, size))
        piece = ""
        size = 0
      }
      piece.append(character)
      size += next
    }
    if size > 0 { result.append((piece, size)) }
    return result
  }

  private static func truncated(_ line: String, width: Int) -> String {
    var kept = line
    while !kept.isEmpty, CJK.columns(kept) + 1 > width { kept.removeLast() }
    while let last = kept.last, last.isWhitespace || last.isPunctuation { kept.removeLast() }
    return kept + ellipsis
  }
}
