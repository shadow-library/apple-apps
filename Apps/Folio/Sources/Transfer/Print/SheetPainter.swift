import CoreGraphics
import CoreText
import FolioCore
import Foundation
import ShadowDesignSystem

/// Draws the marks of one sheet after another. The marks count downwards from the top of the room for words, a PDF upwards from the foot of the paper.
nonisolated struct SheetPainter {
  let context: CGContext
  let setup: SheetSetup
  let typesetter: PrintTypesetter
  let pictures: PrintPictureBook
  let symbols: [PrintSymbol: CGImage]
  let places: [PrintPlace: PrintedSheets.Place]
  let locale: Locale

  /// The name a place has in the file.
  static func name(of place: PrintPlace) -> String {
    switch place {
    case .page(let id): "page-\(id)"
    case .block(let id): "block-\(id)"
    }
  }

  func paint(_ marks: [SheetMark], sheet: Int) {
    context.beginPDFPage(nil)
    context.textMatrix = .identity
    var open: PrintParagraph?
    for mark in marks {
      if case .line(let paragraph, let line) = mark.shape {
        // The lines of a paragraph are one thing to a screen reader.
        if open != paragraph {
          if open != nil { CGPDFContextEndTag(context) }
          CGPDFContextBeginTag(context, Self.tag(paragraph.role), tagFacts([:]))
          open = paragraph
        }
        paint(line, of: paragraph, in: mark.frame)
        continue
      }
      if open != nil { CGPDFContextEndTag(context) }
      open = nil
      paint(mark, sheet: sheet)
    }
    if open != nil { CGPDFContextEndTag(context) }
    context.endPDFPage()
  }

  func onPaper(_ frame: CGRect) -> CGRect {
    CGRect(x: setup.content.minX + frame.minX, y: setup.size.height - setup.content.minY - frame.maxY, width: frame.width, height: frame.height)
  }

  private static func tag(_ role: PrintParagraph.Role) -> CGPDFTagType {
    switch role {
    case .heading(1): .header1
    case .heading(2): .header2
    case .heading(3): .header3
    case .heading: .header4
    case .code: .code
    case .caption: .caption
    case .text, .cell: .paragraph
    }
  }

  private func paint(_ mark: SheetMark, sheet: Int) {
    let frame = onPaper(mark.frame)
    switch mark.shape {
    case .line: break
    case .ground(let ink, let radius):
      context.setFillColor(ink.color)
      if radius > 0 {
        context.addPath(Self.rounded(frame, radius))
        context.fillPath()
      } else {
        context.fill(frame)
      }
    case .border(let ink, let radius):
      context.setStrokeColor(ink.color)
      context.setLineWidth(0.75)
      context.addPath(Self.rounded(frame.insetBy(dx: 0.375, dy: 0.375), radius))
      context.strokePath()
    case .picture(let blob, let name, let offset, let radius):
      guard let image = pictures.next(blob) else { return }
      tagged(.figure, name) { paint(image, in: frame, offset: offset, radius: radius) }
    case .symbol(let name, let ink):
      guard let image = symbols[PrintSymbol(name: name, ink: ink)] else { return }
      context.draw(image, in: frame)
    case .emoji(let text): paint(emoji: text, in: frame)
    case .bullet(let level, let ink): paint(bullet: level, ink, in: frame)
    case .checkbox(let isOn): paint(checkbox: isOn, in: frame)
    case .disclosure(let ink):
      context.setFillColor(ink.color)
      context.move(to: CGPoint(x: frame.minX, y: frame.maxY - frame.height * 0.2))
      context.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY - frame.height * 0.2))
      context.addLine(to: CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.2))
      context.closePath()
      context.fillPath()
    case .number(let place, let face, let ink, let side):
      guard let target = places[place] else { return }
      let run = PrintRun(text: (target.sheet + 1).formatted(.number.grouping(.never).locale(locale)), face: face, ink: ink)
      let paragraph = PrintParagraph([run], face: face, side: side)
      guard let line = typesetter.lines(of: paragraph, in: .infinity).first else { return }
      paint(line, of: paragraph, in: mark.frame)
    case .link(let link): paint(link, in: frame)
    case .place(let place):
      guard places[place] == PrintedSheets.Place(sheet: sheet, y: mark.frame.minY) else { return }
      // A little of what is above stays in sight.
      context.addDestination(Self.name(of: place) as CFString, at: CGPoint(x: 0, y: min(frame.maxY + 8, setup.size.height)))
    }
  }

  private func paint(_ line: PrintLine, of paragraph: PrintParagraph, in frame: CGRect) {
    let set = typesetter.line(line, of: paragraph)
    let flush: CGFloat =
      switch paragraph.side {
      case .start: paragraph.isRightToLeft ? 1 : 0
      case .center: 0.5
      case .end: paragraph.isRightToLeft ? 0 : 1
      }
    let paper = onPaper(frame)
    let origin = CGPoint(x: paper.minX + CGFloat(CTLineGetPenOffsetForFlush(set, flush, Double(frame.width))), y: paper.maxY - line.ascent)
    let pieces = pieces(of: set, in: paragraph, at: origin)
    for piece in pieces { if let ground = piece.run.ground { paint(ground, below: piece, ascent: line.ascent, descent: line.descent) } }
    context.textPosition = origin
    CTLineDraw(set, context)
    for piece in pieces {
      let size = piece.run.face.size
      if piece.run.isUnderlined { rule(below: piece, at: -size * 0.12, height: max(size * 0.045, 0.4)) }
      if piece.run.isStruck { rule(below: piece, at: size * 0.25, height: max(size * 0.055, 0.5)) }
      if let link = piece.run.link { paint(link, in: CGRect(x: piece.x, y: origin.y - line.descent, width: piece.width, height: line.height)) }
    }
  }

  /// A stretch of a line in one style, from left to right.
  private struct Piece {
    let run: PrintRun
    let x: CGFloat
    let baseline: CGFloat
    let width: CGFloat
  }

  private func pieces(of line: CTLine, in paragraph: PrintParagraph, at origin: CGPoint) -> [Piece] {
    guard paragraph.runs.contains(where: { $0.ground != nil || $0.isUnderlined || $0.isStruck || $0.link != nil }) else { return [] }
    let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    return runs.compactMap { run in
      let facts = CTRunGetAttributes(run) as NSDictionary
      guard CTRunGetGlyphCount(run) > 0, let index = (facts[PrintTypesetter.runKey.rawValue] as? NSNumber)?.intValue, paragraph.runs.indices.contains(index) else { return nil }
      var first = CGPoint.zero
      CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
      return Piece(
        run: paragraph.runs[index], x: origin.x + first.x, baseline: origin.y, width: CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil)))
    }
  }

  private func paint(_ ground: PrintInk, below piece: Piece, ascent: CGFloat, descent: CGFloat) {
    let frame = CGRect(x: piece.x, y: piece.baseline - descent, width: piece.width, height: ascent + descent).insetBy(dx: -0.5, dy: 0.5)
    context.setFillColor(ground.color)
    context.addPath(Self.rounded(frame, 2))
    context.fillPath()
  }

  private func rule(below piece: Piece, at height: CGFloat, height thickness: CGFloat) {
    context.setFillColor(piece.run.ink.color)
    context.fill(CGRect(x: piece.x, y: piece.baseline + height, width: piece.width, height: thickness))
  }

  private func paint(_ link: PrintLink, in frame: CGRect) {
    switch link {
    case .address(let address): if let url = URL(string: address) { context.setURL(url as CFURL, for: frame) }
    case .place(let place): if places[place] != nil { context.setDestination(Self.name(of: place) as CFString, for: frame) }
    }
  }

  private func paint(_ image: CGImage, in frame: CGRect, offset: Int?, radius: CGFloat) {
    context.saveGState()
    defer { context.restoreGState() }
    context.addPath(Self.rounded(frame, radius))
    context.clip()
    context.interpolationQuality = .high
    context.draw(image, in: offset.map { Self.filling(frame, with: CGSize(width: image.width, height: image.height), offset: $0) } ?? frame)
  }

  /// Where a picture goes that fills a frame of another shape. `offset` is how far down the visible band sits.
  static func filling(_ frame: CGRect, with size: CGSize, offset: Int) -> CGRect {
    guard size.width > 0, size.height > 0 else { return frame }
    let scale = max(frame.width / size.width, frame.height / size.height)
    let whole = CGSize(width: size.width * scale, height: size.height * scale)
    let hidden = whole.height - frame.height
    return CGRect(x: frame.midX - whole.width / 2, y: frame.minY - hidden * (1 - CGFloat(offset) / 1000), width: whole.width, height: whole.height)
  }

  private func paint(emoji: String, in frame: CGRect) {
    let face = PrintFace(size: frame.height * 0.84)
    let paragraph = PrintParagraph([PrintRun(text: emoji, face: face, ink: PrintInk(.textPrimary))], face: face)
    guard let line = typesetter.lines(of: paragraph, in: .infinity).first else { return }
    context.textPosition = CGPoint(x: frame.midX - line.width / 2, y: frame.midY - (line.ascent - line.descent) / 2)
    CTLineDraw(typesetter.line(line, of: paragraph), context)
  }

  private func paint(bullet level: Int, _ ink: PrintInk, in frame: CGRect) {
    switch level % 3 {
    case 0:
      context.setFillColor(ink.color)
      context.fillEllipse(in: frame)
    case 1:
      context.setStrokeColor(ink.color)
      context.setLineWidth(0.8)
      context.strokeEllipse(in: frame.insetBy(dx: 0.4, dy: 0.4))
    default:
      context.setFillColor(ink.color)
      context.fill(frame.insetBy(dx: frame.width * 0.05, dy: frame.height * 0.05))
    }
  }

  private func paint(checkbox isOn: Bool, in frame: CGRect) {
    let radius = frame.width * 0.22
    guard isOn else {
      context.setStrokeColor(PrintInk(.borderControl).color)
      context.setLineWidth(1)
      context.addPath(Self.rounded(frame.insetBy(dx: 0.5, dy: 0.5), radius))
      context.strokePath()
      return
    }
    context.setFillColor(PrintInk(.accent).color)
    context.addPath(Self.rounded(frame, radius))
    context.fillPath()
    context.setStrokeColor(PrintInk(.onAccent).color)
    context.setLineWidth(frame.width * 0.13)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: frame.minX + frame.width * 0.25, y: frame.minY + frame.height * 0.5))
    context.addLine(to: CGPoint(x: frame.minX + frame.width * 0.43, y: frame.minY + frame.height * 0.31))
    context.addLine(to: CGPoint(x: frame.minX + frame.width * 0.76, y: frame.minY + frame.height * 0.69))
    context.strokePath()
  }

  private func tagged(_ type: CGPDFTagType, _ words: String, _ paint: () -> Void) {
    // An icon says nothing.
    guard !words.isEmpty else { return paint() }
    CGPDFContextBeginTag(context, type, tagFacts([CGPDFTagProperty.alternativeText.rawValue: words]))
    paint()
    CGPDFContextEndTag(context)
  }

  private func tagFacts(_ facts: [CFString: String]) -> CFDictionary {
    var facts = facts
    if let language = typesetter.language { facts[CGPDFTagProperty.languageText.rawValue] = language }
    return facts as CFDictionary
  }

  private static func rounded(_ frame: CGRect, _ radius: CGFloat) -> CGPath {
    let radius = max(min(radius, frame.width / 2, frame.height / 2), 0)
    return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
  }
}
