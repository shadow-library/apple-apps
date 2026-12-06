import Foundation

/// `matches` are UTF-16 offsets into `text`, always on grapheme boundaries, so they convert straight to an `NSRange` or an `AttributedString` range.
public struct SearchSnippet: Sendable, Equatable {
  public let text: String
  public let matches: [Range<Int>]
  public let isTruncatedAtStart: Bool
  public let isTruncatedAtEnd: Bool
}

enum SnippetBuilder {
  static let windowLength = 120
  private static let leadingContext = 30
  private static let boundarySlack = 12
  private static let maximumMatches = 64

  static func make(_ text: String, terms: [String]) -> SearchSnippet {
    let characters = Array(text)
    var offsets = [Int]()
    offsets.reserveCapacity(characters.count + 1)
    var position = 0
    for character in characters {
      offsets.append(position)
      position += character.utf16.count
    }
    offsets.append(position)
    let matches = matchRanges(in: text, terms: terms, offsets: offsets)
    guard characters.count > windowLength else { return SearchSnippet(text: text, matches: matches, isTruncatedAtStart: false, isTruncatedAtEnd: false) }
    let anchor = matches.first.map { boundary(of: $0.lowerBound, in: offsets) } ?? 0
    var start = max(0, anchor - leadingContext)
    var end = min(characters.count, start + windowLength)
    start = max(0, end - windowLength)
    let anchorEnd = matches.first.map { boundary(of: $0.upperBound, in: offsets) } ?? start
    if start > 0, let moved = (start..<min(start + boundarySlack, anchor)).first(where: { characters[$0 - 1].isWhitespace && !characters[$0].isWhitespace }) { start = moved }
    if end < characters.count, let moved = ((min(max(end - boundarySlack, anchorEnd), end))..<end).last(where: { characters[$0].isWhitespace }) { end = moved }
    while end > start, characters[end - 1].isWhitespace { end -= 1 }
    let windowStart = offsets[start]
    let windowEnd = offsets[end]
    let clipped = matches.compactMap { match -> Range<Int>? in
      let lower = max(match.lowerBound, windowStart)
      let upper = min(match.upperBound, windowEnd)
      guard lower < upper else { return nil }
      return (lower - windowStart)..<(upper - windowStart)
    }
    return SearchSnippet(text: String(characters[start..<end]), matches: clipped, isTruncatedAtStart: start > 0, isTruncatedAtEnd: end < characters.count)
  }

  static func matchRanges(in text: String, terms: [String], offsets: [Int]) -> [Range<Int>] {
    let string = text as NSString
    var found = [NSRange]()
    for term in terms {
      var from = 0
      var count = 0
      while from < string.length, count < maximumMatches {
        count += 1
        let range = string.range(of: term, options: SearchFolding.options, range: NSRange(location: from, length: string.length - from))
        guard range.location != NSNotFound else { break }
        found.append(range)
        from = range.location + max(range.length, 1)
      }
    }
    var merged = [Range<Int>]()
    let aligned = found.map { snapped(Range(uncheckedBounds: ($0.location, $0.location + $0.length)), in: offsets) }
    for range in aligned.sorted(by: { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }) {
      guard let last = merged.last, range.lowerBound <= last.upperBound else {
        merged.append(range)
        continue
      }
      merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
    }
    return merged
  }

  private static func snapped(_ range: Range<Int>, in offsets: [Int]) -> Range<Int> {
    let index = boundary(of: range.lowerBound, in: offsets)
    let lower = offsets[offsets[index] == range.lowerBound ? index : max(index - 1, 0)]
    let upper = offsets[boundary(of: range.upperBound, in: offsets)]
    return lower..<max(upper, lower)
  }

  private static func boundary(of offset: Int, in offsets: [Int]) -> Int {
    var low = 0
    var high = offsets.count - 1
    while low < high {
      let middle = (low + high) / 2
      if offsets[middle] < offset { low = middle + 1 } else { high = middle }
    }
    return low
  }
}
