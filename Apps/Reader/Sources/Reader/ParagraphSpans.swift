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
    let place = min(max(within, 0), 0.999)
    let fraction = reachedEnd ? 1 : (Double(index) + place) / Double(paragraphs.count)
    return ReadingAnchor(chapter: chapter, fraction: ReadingFraction(clamping: fraction), paragraphIndex: index, paragraphHash: span.identity.hash)
  }

  /// Expects an anchor already relocated into this chapter's document.
  func offset(for anchor: ReadingAnchor) -> Int {
    guard !paragraphs.isEmpty else { return 0 }
    if anchor.paragraphIndex == 0, anchor.fraction == .start { return 0 }
    let index = min(max(anchor.paragraphIndex, 0), paragraphs.count - 1)
    let span = paragraphs[index]
    let within = anchor.fraction.value * Double(paragraphs.count) - Double(index)
    guard within > 0, within < 1 else { return span.range.location }
    return span.range.location + Int((within * Double(span.range.length)).rounded(.down))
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
