import Foundation
import ReaderCore

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

nonisolated struct ParagraphSpan: Hashable, Sendable {
  let identity: ParagraphIdentity
  let range: NSRange
}

/// A fraction is (paragraph index + place within it) / paragraph count, the form `ReadingAnchor.relocate` keeps across revisions.
nonisolated struct ParagraphSpans: Hashable, Sendable {
  /// The places within a paragraph that mean its last character, and the text after it that belongs to no paragraph.
  private static let lastPlace = 0.998
  private static let gapPlace = 0.999
  private static let pageSlack = [1, 4, 16, 64]

  let chapter: ChapterID
  let paragraphs: [ParagraphSpan]
  let length: Int

  func index(containing offset: Int) -> Int? {
    guard !paragraphs.isEmpty else { return nil }
    var low = 0
    var high = paragraphs.count - 1
    while low < high {
      let middle = (low + high + 1) / 2
      if paragraphs[middle].range.location <= offset { low = middle } else { high = middle - 1 }
    }
    return low
  }

  func anchor(at offset: Int, reachedEnd: Bool) -> ReadingAnchor {
    guard let index = index(containing: offset) else {
      return ReadingAnchor(chapter: chapter, fraction: reachedEnd ? .end : .start, paragraphIndex: 0, paragraphHash: nil)
    }
    let span = paragraphs[index]
    let within = span.range.length > 0 ? Double(offset - span.range.location) / Double(span.range.length) : 0
    let place = offset > NSMaxRange(span.range) ? Self.gapPlace : min(max(within, 0), Self.lastPlace)
    let fraction = reachedEnd ? 1 : (Double(index) + place) / Double(paragraphs.count)
    return ReadingAnchor(chapter: chapter, fraction: ReadingFraction(clamping: fraction), paragraphIndex: index, paragraphHash: span.identity.hash)
  }

  /// A place that opens the same page again. A page may start between two paragraphs, on a rule, a bullet or a footnote's number, and a stored fraction is too
  /// coarse for every character of a long chapter.
  func anchor(ofPage page: NSRange, reachedEnd: Bool) -> ReadingAnchor {
    let start = anchor(at: page.location, reachedEnd: reachedEnd)
    guard !reachedEnd, let index = index(containing: page.location) else { return start }
    let startsBetweenParagraphs = page.location > NSMaxRange(paragraphs[index].range)
    let next = startsBetweenParagraphs ? range(ofParagraph: index + 1)?.location : nil
    let places = [next ?? page.location] + Self.pageSlack.map { page.location + $0 }
    return places.lazy.map { anchor(at: $0, reachedEnd: false) }.first { NSLocationInRange(offset(for: $0), page) } ?? start
  }

  /// Expects an anchor already relocated into this chapter's document.
  func offset(for anchor: ReadingAnchor) -> Int {
    guard !paragraphs.isEmpty else { return 0 }
    if anchor.paragraphIndex == 0, anchor.fraction == .start { return 0 }
    let index = min(max(anchor.paragraphIndex, 0), paragraphs.count - 1)
    let span = paragraphs[index]
    let within = anchor.fraction.value * Double(paragraphs.count) - Double(index)
    guard within > 0, within < 1 else { return span.range.location }
    guard within < (Self.lastPlace + Self.gapPlace) / 2 else {
      let next = paragraphs.indices.contains(index + 1) ? paragraphs[index + 1].range.location : length
      return min(NSMaxRange(span.range) + 1, next)
    }
    return span.range.location + Int((within * Double(span.range.length)).rounded())
  }

  func range(ofParagraph index: Int) -> NSRange? {
    paragraphs.indices.contains(index) ? paragraphs[index].range : nil
  }

  func matches(of query: String, inParagraph index: Int, of text: String) -> [NSRange] {
    guard let range = range(ofParagraph: index) else { return [] }
    let string = text as NSString
    if range.length == 1, string.character(at: range.location) == UInt16(NSTextAttachment.character) { return [range] }
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    var found = [NSRange]()
    for term in query.split(whereSeparator: \.isWhitespace) {
      var searched = range
      while searched.length > 0 {
        let match = string.range(of: String(term), options: options, range: searched)
        guard match.location != NSNotFound, match.length > 0 else { break }
        found.append(match)
        let next = NSMaxRange(match)
        searched = NSRange(location: next, length: NSMaxRange(range) - next)
      }
    }
    return found.sorted { $0.location < $1.location }
  }
}
