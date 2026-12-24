import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// The pieces of a text diff as words on screen and as words to hear.
nonisolated enum DiffText {
  enum Style {
    /// Both texts as one: what went is struck through, what came is underlined.
    case merged
    /// One of two texts beside each other: the words the other does not have are marked alike in both.
    case side
    /// No marks, where a whole line is marked.
    case plain
  }

  static func attributed(_ pieces: [DiffPiece], _ style: Style = .merged) -> AttributedString {
    pieces.reduce(into: AttributedString()) { result, piece in
      for span in piece.text.spans {
        var part = AttributedString(span.text)
        part.inlinePresentationIntent = intent(of: span.style.marks)
        mark(&part, piece.change, style)
        result += part
      }
    }
  }

  /// The older or the newer of the two texts, with what only it has marked.
  static func side(_ diff: TextDiff, _ only: DiffPiece.Change) -> [DiffPiece] { diff.pieces.filter { $0.change == .same || $0.change == only } }

  static func spoken(_ pieces: [DiffPiece]) -> String {
    pieces.map { piece in
      let words = piece.text.plain.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !words.isEmpty else { return "" }
      switch piece.change {
      case .same: return words
      case .removed: return String(localized: "removed “\(words)”", table: "History")
      case .added: return String(localized: "added “\(words)”", table: "History")
      }
    }.filter { !$0.isEmpty }.joined(separator: ", ")
  }

  /// One of two texts, and which of its words the other does not have.
  static func spokenSide(_ pieces: [DiffPiece]) -> String {
    let whole = pieces.map(\.text.plain).joined()
    let own = pieces.filter { $0.change != .same }.map { $0.text.plain.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    guard !own.isEmpty, own.count < pieces.count else { return whole }
    let words = own.joined(separator: ", ")
    return "\(whole). \(String(localized: "Only here: \(words)", table: "History"))"
  }

  private static func intent(of marks: TextMarks) -> InlinePresentationIntent? {
    var intent = InlinePresentationIntent()
    if marks.contains(.bold) { intent.insert(.stronglyEmphasized) }
    if marks.contains(.italic) { intent.insert(.emphasized) }
    if marks.contains(.code) { intent.insert(.code) }
    return intent.isEmpty ? nil : intent
  }

  private static func mark(_ part: inout AttributedString, _ change: DiffPiece.Change, _ style: Style) {
    switch (style, change) {
    case (.plain, _), (_, .same): return
    case (.side, _):
      part.backgroundColor = ShadowColor.warningBgSubtle
      part.foregroundColor = ShadowColor.warningTextOnSubtle
      part.underlineStyle = Text.LineStyle.single
    case (.merged, .removed):
      part.backgroundColor = ShadowColor.dangerBgSubtle
      part.foregroundColor = ShadowColor.dangerTextOnSubtle
      part.strikethroughStyle = Text.LineStyle.single
    case (.merged, .added):
      part.backgroundColor = ShadowColor.successBgSubtle
      part.foregroundColor = ShadowColor.successTextOnSubtle
      part.underlineStyle = Text.LineStyle.single
    }
  }
}
