import CoreGraphics
import FolioCore
import ShadowDesignSystem

/// How words of one kind look on paper.
nonisolated struct PrintLook: Hashable, Sendable {
  var face: PrintFace
  var ink = PrintInk(.textPrimary)
  /// Room between lines, as a share of the size.
  var leading: CGFloat = 0.24
  var role = PrintParagraph.Role.text
  var side = PrintParagraph.Side.start
  /// A to-do that is ticked.
  var isDone = false

  func run(_ span: PrintText.Span) -> PrintRun {
    var run = PrintRun(text: span.text, face: face, ink: ink(of: span), link: span.link)
    if span.marks.contains(.bold) { run.face.weight = .bold }
    if span.marks.contains(.italic) { run.face.isItalic = true }
    if span.marks.contains(.code), role != .code {
      if face.design != .mono { run.face.size *= 0.92 }
      run.face.design = .mono
      run.ground = PrintInk(.fillTrack)
    }
    if let highlight = span.highlight { run.ground = PrintInk(FolioPalette.token(highlight), opacity: FolioPalette.tintOpacity * 1.5) }
    run.isUnderlined = span.link != nil || span.marks.contains(.underline)
    run.isStruck = isDone || span.marks.contains(.strikethrough)
    return run
  }

  func run(_ text: String) -> PrintRun { PrintRun(text: text, face: face, ink: ink) }

  func with(color: FolioColor?) -> PrintLook {
    guard let color else { return self }
    var look = self
    look.ink = PrintInk(FolioPalette.token(color))
    return look
  }

  private func ink(of span: PrintText.Span) -> PrintInk {
    if isDone { return PrintInk(.textSecondary) }
    if let color = span.color { return PrintInk(FolioPalette.token(color)) }
    if case .address = span.link { return PrintInk(.accentText) }
    return ink
  }
}

/// The type of a page: that of the paper is smaller than that of the screen.
nonisolated struct PrintType: Hashable, Sendable {
  let size: CGFloat
  let design: PrintFace.Design

  init(font: PageFont = .sans, isSmall: Bool = false) {
    size = isSmall ? 9.5 : 11
    design =
      switch font {
      case .sans: .plain
      case .serif: .serif
      case .mono: .mono
      }
  }

  var body: PrintLook { PrintLook(face: PrintFace(size: size, design: design)) }
  var title: PrintLook { PrintLook(face: PrintFace(size: size * 2.2, weight: .bold, design: design), leading: 0.1, role: .heading(level: 1)) }
  var summary: PrintLook { PrintLook(face: PrintFace(size: size * 1.1, design: design), ink: PrintInk(.textSecondary)) }
  var caption: PrintLook { PrintLook(face: PrintFace(size: size * 0.82, design: design), ink: PrintInk(.textSecondary), leading: 0.18, role: .caption) }
  var code: PrintLook { PrintLook(face: PrintFace(size: size * 0.82, design: .mono), leading: 0.28, role: .code) }

  func heading(_ level: Int) -> PrintLook {
    let (share, weight): (CGFloat, PrintFace.Weight) =
      switch level {
      case ...1: (1.72, .bold)
      case 2: (1.4, .semibold)
      default: (1.16, .semibold)
      }
    return PrintLook(face: PrintFace(size: size * share, weight: weight, design: design), leading: 0.12, role: .heading(level: min(max(level, 1), 3) + 1))
  }

  func cell(isHeader: Bool, isNumber: Bool, scale: CGFloat) -> PrintLook {
    let face = PrintFace(size: size * 0.82 * scale, weight: isHeader ? .semibold : .regular, design: isNumber && design == .plain ? .digits : design)
    return PrintLook(face: face, leading: 0.14, role: .cell, side: isNumber ? .end : .start)
  }
}
