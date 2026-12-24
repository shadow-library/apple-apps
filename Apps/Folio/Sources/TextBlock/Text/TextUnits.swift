import FolioCore

/// Offsets in a text view against those in the block's text. They differ only by mentions, which take one place in the view.
nonisolated struct TextUnits: Equatable {
  private struct Mention: Equatable {
    let start: Int
    let length: Int
    let shown: Int
  }

  private let mentions: [Mention]
  let length: Int

  init(_ text: RichText) {
    var (start, shown, mentions) = (0, 0, [Mention]())
    for span in text.spans {
      let length = span.text.utf16.count
      if span.style.isMention {
        mentions.append(Mention(start: start, length: length, shown: shown))
        shown += 1
      } else {
        shown += length
      }
      start += length
    }
    self.mentions = mentions
    length = start
  }

  var shownLength: Int { shown(length) }

  /// Where an offset of the text is in the view. One inside a mention goes to its nearer side.
  func shown(_ offset: Int) -> Int {
    var saved = 0
    for mention in mentions {
      if offset <= mention.start { break }
      let end = mention.start + mention.length
      if offset < end { return mention.shown + (offset - mention.start < end - offset ? 0 : 1) }
      saved += mention.length - 1
    }
    return offset - saved
  }

  func shown(_ range: Range<Int>) -> Range<Int> {
    let lower = shown(range.lowerBound)
    return lower..<max(shown(range.upperBound), lower)
  }

  func offset(_ shown: Int) -> Int {
    mentions.reduce(shown) { offset, mention in mention.shown < shown ? offset + mention.length - 1 : offset }
  }

  func range(_ shown: Range<Int>) -> Range<Int> { offset(shown.lowerBound)..<offset(shown.upperBound) }
}
