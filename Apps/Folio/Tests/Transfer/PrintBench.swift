import CoreGraphics
import FolioCore
import Foundation
import ShadowDesignSystem
import ShadowSync

@testable import Folio

/// Letters of one width and lines of one height, so that a test can count.
nonisolated struct PlainMeasure: PrintMeasuring {
  static let letter: CGFloat = 5
  static let ascent: CGFloat = 8
  static let descent: CGFloat = 2

  func lines(of paragraph: PrintParagraph, in width: CGFloat) -> [PrintLine] {
    let units = Array(paragraph.text.utf16)
    let limit = width.isFinite ? max(Int(width / Self.letter), 1) : Int.max
    var lines: [PrintLine] = []
    var start = 0
    repeat {
      let rest = units[start...]
      var end = start + min(limit, rest.count)
      if let hard = rest.prefix(end - start).firstIndex(of: 10) {
        end = hard + 1
      } else if end < units.count, let space = units[start..<end].lastIndex(of: 32) {
        end = space + 1
      }
      lines.append(PrintLine(range: start..<end, width: CGFloat(end - start) * Self.letter, ascent: Self.ascent, descent: Self.descent))
      start = end
    } while start < units.count
    return lines
  }
}

nonisolated enum PrintBench {
  static let words = PrintWords(contents: "Contents", tags: "Tags", created: "Created", edited: "Edited")

  static let sample = """
    # Beginning

    Some words with **weight**, a [link](https://example.com) and `code`.

    - First
      - Inside
    - Second

    1. One
    2. Two

    - [x] Done
    - [ ] Open

    > A quote
    > of two lines

    ```swift
    let value = 1
    ```

    | Name | Number |
    | --- | --- |
    | A | 1 |
    | B | 2 |

    ---

    ## End

    مرحبا بالعالم
    """

  static func composer(_ size: CGSize = CGSize(width: 400, height: 300), language: String? = "en", pictures: [BlobID: CGSize] = [:]) -> PrintComposer {
    PrintComposer(size: size, language: language, measure: PlainMeasure(), pictures: pictures, words: words, locale: Locale(identifier: "en_US"))
  }

  static func paragraph(_ text: String, leading: CGFloat = 0) -> PrintParagraph {
    let face = PrintFace(size: 10)
    return PrintParagraph([PrintRun(text: text, face: face, ink: PrintInk(.textPrimary))], face: face, leading: leading)
  }

  /// A paragraph of so many lines, each of which says which one it is.
  static func text(_ name: String, lines count: Int) -> TextPiece {
    let paragraph = paragraph((1...count).map { "\(name)\($0)" }.joined(separator: "\n"))
    return TextPiece(paragraph, lines: PlainMeasure().lines(of: paragraph, in: 400)[...], x: 0, width: 400)
  }

  /// The words on a sheet, line by line in the order they are drawn.
  static func lines(_ marks: [SheetMark]) -> [String] {
    marks.compactMap { mark in
      guard case .line(let paragraph, let line) = mark.shape else { return nil }
      let units = Array(paragraph.text.utf16)[line.range]
      return String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }

  static func sheets(_ piece: any PrintPiece, height: CGFloat) -> [[String]] { PrintLayout.cut(piece, into: height).map(lines) }

  static func bottom(_ marks: [SheetMark]) -> CGFloat { marks.map(\.frame.maxY).max() ?? 0 }
}
