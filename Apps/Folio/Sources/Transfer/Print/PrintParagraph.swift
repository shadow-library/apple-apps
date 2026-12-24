import CoreGraphics
import FolioCore
import ShadowDesignSystem

nonisolated struct PrintInk: Hashable, Sendable {
  var token: ShadowColorToken
  var opacity = 1.0

  init(_ token: ShadowColorToken, opacity: Double = 1) {
    self.token = token
    self.opacity = opacity
  }
}

nonisolated struct PrintFace: Hashable, Sendable {
  enum Design: Hashable, Sendable {
    case plain, serif, mono
    /// Digits of one width, so that numbers stand below one another.
    case digits
  }

  enum Weight: Hashable, Sendable {
    case regular, semibold, bold
  }

  var size: CGFloat
  var weight = Weight.regular
  var design = Design.plain
  var isItalic = false
}

nonisolated struct PrintRun: Hashable, Sendable {
  var text: String
  var face: PrintFace
  var ink: PrintInk
  var ground: PrintInk?
  var isUnderlined = false
  var isStruck = false
  var link: PrintLink?
}

/// Words that are set together, one line after another.
nonisolated struct PrintParagraph: Hashable, Sendable {
  enum Side: Hashable, Sendable {
    case start, center, end
  }

  /// What a screen reader is told about the words.
  enum Role: Hashable, Sendable {
    case text, code, caption, cell
    case heading(level: Int)
  }

  let runs: [PrintRun]
  let text: String
  /// That of a line without words, and the least a line takes.
  let face: PrintFace
  var side = Side.start
  var isRightToLeft = false
  /// Room between two lines.
  var leading: CGFloat = 0
  var role = Role.text

  init(_ runs: [PrintRun], face: PrintFace, side: Side = .start, isRightToLeft: Bool = false, leading: CGFloat = 0, role: Role = .text) {
    self.runs = runs
    text = runs.map(\.text).joined()
    self.face = face
    self.side = side
    self.isRightToLeft = isRightToLeft
    self.leading = leading
    self.role = role
  }
}

/// One line of a paragraph as the type sets it.
nonisolated struct PrintLine: Hashable, Sendable {
  /// In UTF-16 units of the paragraph's text.
  let range: Range<Int>
  let width: CGFloat
  let ascent: CGFloat
  let descent: CGFloat

  var height: CGFloat { ascent + descent }
}

/// Says how words break into lines. The layout asks for nothing else, so that it can be tested without fonts.
nonisolated protocol PrintMeasuring {
  /// At least one line, however little there is to set.
  func lines(of paragraph: PrintParagraph, in width: CGFloat) -> [PrintLine]
}
