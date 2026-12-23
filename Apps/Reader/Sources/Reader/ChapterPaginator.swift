import Foundation
import ReaderCore

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

nonisolated struct PageKey: Hashable, Sendable {
  let chapter: ChapterID
  let sha256: ContentDigest
  let layout: String
  let width: Int
  let height: Int

  init(chapter: ChapterID, sha256: ContentDigest, style: ChapterStyle, size: CGSize) {
    self.chapter = chapter
    self.sha256 = sha256
    layout = style.layoutKey
    width = Int(size.width.rounded(.down))
    height = Int(size.height.rounded(.down))
  }

  var size: CGSize { CGSize(width: width, height: height) }
}

nonisolated struct ChapterPages: Hashable, Sendable {
  let ranges: [NSRange]

  var count: Int { ranges.count }

  func page(containing offset: Int) -> Int {
    guard let first = ranges.first, offset > first.location else { return 0 }
    var low = 0
    var high = ranges.count - 1
    while low < high {
      let middle = (low + high + 1) / 2
      if ranges[middle].location <= offset { low = middle } else { high = middle - 1 }
    }
    return low
  }
}

/// Pages are measured with TextKit 1 because `PageTextView` shows them with it; TextKit 2 breaks lines differently.
nonisolated enum ChapterPaginator {
  static let pageLimit = 20_000

  static func paginate(_ text: NSAttributedString, pageSize: CGSize) -> ChapterPages {
    paginate(text, pageSize: pageSize) { false } ?? ChapterPages(ranges: [NSRange(location: 0, length: text.length)])
  }

  static func paginate(_ text: NSAttributedString, pageSize: CGSize, isCancelled: () -> Bool) -> ChapterPages? {
    guard text.length > 0, pageSize.width >= 1, pageSize.height >= 1 else { return ChapterPages(ranges: [NSRange(location: 0, length: text.length)]) }
    let storage = NSTextStorage(attributedString: text)
    let manager = NSLayoutManager()
    storage.addLayoutManager(manager)
    var ranges = [NSRange]()
    var location = 0
    while location < storage.length, ranges.count < pageLimit {
      if isCancelled() { return nil }
      let container = NSTextContainer(size: pageSize)
      container.lineFragmentPadding = 0
      manager.addTextContainer(container)
      var end = characterEnd(of: container, in: manager)
      if let earlier = keptEnd(end, from: location, in: storage) {
        let line = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: earlier), effectiveRange: nil)
        container.size = CGSize(width: pageSize.width, height: max(1, line.minY))
        end = characterEnd(of: container, in: manager)
      }
      end = endWithPadding(end, in: storage)
      guard end > location else {
        ranges.append(NSRange(location: location, length: storage.length - location))
        break
      }
      ranges.append(NSRange(location: location, length: end - location))
      location = end
    }
    if location < storage.length, let last = ranges.popLast() { ranges.append(NSRange(location: last.location, length: storage.length - last.location)) }
    return ChapterPages(ranges: ranges.isEmpty ? [NSRange(location: 0, length: text.length)] : ranges)
  }

  private static func characterEnd(of container: NSTextContainer, in manager: NSLayoutManager) -> Int {
    NSMaxRange(manager.characterRange(forGlyphRange: manager.glyphRange(for: container), actualGlyphRange: nil))
  }

  private static func keptEnd(_ end: Int, from start: Int, in text: NSAttributedString) -> Int? {
    guard end < text.length else { return nil }
    let string = text.string as NSString
    var kept = end
    while kept > start, text.attribute(.keepsWithNext, at: kept - 1, effectiveRange: nil) != nil {
      kept = string.paragraphRange(for: NSRange(location: kept - 1, length: 0)).location
    }
    return kept < end && kept > start ? kept : nil
  }

  private static func endWithPadding(_ end: Int, in text: NSAttributedString) -> Int {
    var padded = end
    while padded < text.length, text.attribute(.staysWithPrevious, at: padded, effectiveRange: nil) != nil { padded += 1 }
    return padded
  }

  /// A page that starts inside a paragraph continues it: no first-line indent and no space above, as in the full layout.
  static func pageText(_ range: NSRange, of text: NSAttributedString) -> NSAttributedString {
    let bounded = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
    let page = NSMutableAttributedString(attributedString: text.attributedSubstring(from: bounded))
    guard page.length > 0 else { return page }
    let isContinuation = bounded.location > 0 && (text.string as NSString).character(at: bounded.location - 1) != 0x0A
    let firstParagraph = (page.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
    page.enumerateAttribute(.paragraphStyle, in: firstParagraph) { value, range, _ in
      guard let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { return }
      style.paragraphSpacingBefore = 0
      if isContinuation { style.firstLineHeadIndent = style.headIndent }
      page.addAttribute(.paragraphStyle, value: style, range: range)
    }
    return page
  }
}
