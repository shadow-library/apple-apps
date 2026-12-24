import CoreGraphics
import CoreText
import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// Sets words with the system’s type. It belongs to the one task that makes a document, and keeps the fonts that task has used.
nonisolated final class PrintTypesetter: PrintMeasuring {
  /// Says which run of the paragraph a piece of a line comes from.
  static let runKey = NSAttributedString.Key("com.shadow.apps.folio.print.run")

  let language: String?
  private var fonts: [PrintFace: BlockTextFont] = [:]
  /// The lines of a paragraph are drawn one after another.
  private var last: (paragraph: PrintParagraph, typesetter: CTTypesetter)?

  init(language: String?) {
    self.language = language
  }

  func font(_ face: PrintFace) -> BlockTextFont {
    if let font = fonts[face] { return font }
    let font = Self.font(face)
    fonts[face] = font
    return font
  }

  func lines(of paragraph: PrintParagraph, in width: CGFloat) -> [PrintLine] {
    let font = font(paragraph.face)
    let ascent = font.ascender
    let descent = abs(font.descender)
    let length = paragraph.text.utf16.count
    guard length > 0 else { return [PrintLine(range: 0..<0, width: 0, ascent: ascent, descent: descent)] }
    let typesetter = typesetter(for: paragraph)
    let room = width.isFinite ? Double(width) : 1_000_000
    var lines: [PrintLine] = []
    var start = 0
    while start < length {
      var count = CTTypesetterSuggestLineBreak(typesetter, start, room)
      if count <= 0 { count = max(CTTypesetterSuggestClusterBreak(typesetter, start, room), 1) }
      count = min(count, length - start)
      var line = bounds(start, count, of: typesetter)
      // A word that is longer than the line goes on in the next one.
      if line.width > room + 1 {
        let fitting = CTTypesetterSuggestClusterBreak(typesetter, start, room)
        if fitting > 0, fitting < count { line = bounds(start, fitting, of: typesetter) }
      }
      lines.append(PrintLine(range: line.range, width: line.width, ascent: max(line.ascent, ascent), descent: max(line.descent, descent)))
      start = line.range.upperBound
    }
    return lines
  }

  func line(_ line: PrintLine, of paragraph: PrintParagraph) -> CTLine {
    CTTypesetterCreateLine(typesetter(for: paragraph), CFRange(location: line.range.lowerBound, length: line.range.count))
  }

  private func bounds(_ start: Int, _ count: Int, of typesetter: CTTypesetter) -> PrintLine {
    let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil) - CTLineGetTrailingWhitespaceWidth(line)
    return PrintLine(range: start..<start + count, width: CGFloat(width), ascent: ascent, descent: descent)
  }

  private func typesetter(for paragraph: PrintParagraph) -> CTTypesetter {
    if let last, last.paragraph == paragraph { return last.typesetter }
    let typesetter = CTTypesetterCreateWithAttributedString(attributed(paragraph))
    last = (paragraph, typesetter)
    return typesetter
  }

  private func attributed(_ paragraph: PrintParagraph) -> NSAttributedString {
    let text = NSMutableAttributedString()
    for (index, run) in paragraph.runs.enumerated() {
      var attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font(run.face),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): run.ink.color,
        Self.runKey: NSNumber(value: index),
      ]
      if let language { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language as NSString }
      text.append(NSAttributedString(string: run.text, attributes: attributes))
    }
    let whole = NSRange(location: 0, length: text.length)
    text.addAttribute(NSAttributedString.Key(kCTParagraphStyleAttributeName as String), value: Self.style(isRightToLeft: paragraph.isRightToLeft), range: whole)
    return text
  }

  private static func style(isRightToLeft: Bool) -> CTParagraphStyle {
    let direction = isRightToLeft ? CTWritingDirection.rightToLeft : .leftToRight
    return withUnsafePointer(to: direction) { pointer in
      let setting = CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: pointer)
      return withUnsafePointer(to: setting) { CTParagraphStyleCreate($0, 1) }
    }
  }

  private static func font(_ face: PrintFace) -> BlockTextFont {
    let weight: BlockTextFont.Weight =
      switch face.weight {
      case .regular: .regular
      case .semibold: .semibold
      case .bold: .bold
      }
    let font =
      switch face.design {
      case .plain, .serif: BlockTextFont.systemFont(ofSize: face.size, weight: weight)
      case .mono: BlockTextFont.monospacedSystemFont(ofSize: face.size, weight: weight)
      case .digits: BlockTextFont.monospacedDigitSystemFont(ofSize: face.size, weight: weight)
      }
    guard face.design == .serif || face.isItalic else { return font }
    var descriptor = font.fontDescriptor
    if face.design == .serif, let serif = descriptor.withDesign(.serif) { descriptor = serif }
    #if canImport(UIKit)
      if face.isItalic, let italic = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) { descriptor = italic }
      return BlockTextFont(descriptor: descriptor, size: face.size)
    #else
      if face.isItalic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
      return BlockTextFont(descriptor: descriptor, size: face.size) ?? font
    #endif
  }
}

extension PrintInk {
  /// Paper is white, so it is the color of the light appearance.
  nonisolated var color: CGColor {
    let rgba = token.rgba(for: .light)
    return CGColor(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha * opacity)
  }
}
