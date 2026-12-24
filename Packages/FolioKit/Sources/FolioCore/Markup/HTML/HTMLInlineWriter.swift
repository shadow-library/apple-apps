/// Writes styled text as HTML, with colors as classes of our stylesheet or, for the clipboard, as styles of their own.
enum HTMLInlineWriter {
  private enum Wrap: Hashable {
    /// A mention is a link of its own, whatever stands beside it.
    case link(String, mention: Int?)
    case date(DateValue, Int)
    case bold
    case italic
    case strikethrough
    case underline
    case color(FolioColor)
    case highlight(FolioColor)
    case code
  }

  /// Never empty: a browser gives a line without anything in it no height, so an empty text is a line break.
  static func text(_ text: RichText, _ links: MarkupLinks, isFragment: Bool) -> String {
    var words = [String]()
    var wraps = [[Wrap]]()
    for (index, span) in text.spans.enumerated() {
      var label = span.text.withPlainBreaks
      var styles = [Wrap]()
      func mention(_ link: MarkupLink?) {
        if let title = link?.title, !title.isEmpty { label = title }
        if let address = link?.address, !address.isEmpty { styles.append(.link(address, mention: index)) }
      }
      switch span.style.target {
      case .url(let address): if !address.isEmpty, MarkupAddress.isAllowed(address) { styles.append(.link(address, mention: nil)) }
      case .page(let page): mention(links.page(page, nil))
      case .block(let page, let block): mention(links.page(page, block))
      case .date(let date):
        label = links.date(date, label)
        styles.append(.date(date, index))
      case nil: break
      }
      let marks = span.style.marks
      if marks.contains(.bold) { styles.append(.bold) }
      if marks.contains(.italic) { styles.append(.italic) }
      if marks.contains(.strikethrough) { styles.append(.strikethrough) }
      if marks.contains(.underline) { styles.append(.underline) }
      if let color = span.style.color { styles.append(.color(color)) }
      if let color = span.style.highlight { styles.append(.highlight(color)) }
      if marks.contains(.code) { styles.append(.code) }
      words.append(label)
      wraps.append(styles)
    }
    let nesting = InlineNesting(wraps)
    var result = ""
    for (index, step) in nesting.steps.enumerated() {
      for pair in step.closes { result += closing(nesting.wraps[pair]) }
      for pair in step.opens { result += opening(nesting.wraps[pair], isFragment) }
      if index < words.count { result += escaped(words[index]) }
    }
    let plain = words.joined().utf8
    // A browser leaves out the last line break of a block.
    if plain.isEmpty || plain.last == MarkupByte.newline { result += "<br>" }
    return hasExactSpace(plain) ? "<span style=\"white-space:pre-wrap\">" + result + "</span>" : result
  }

  private static func escaped(_ text: String) -> String {
    let result = HTMLEscape.text(text)
    return result.utf8.contains(MarkupByte.newline) ? result.replacingSigns { $0 == MarkupByte.newline ? "<br>" : nil } : result
  }

  /// Whether a browser would show other white space than there is.
  private static func hasExactSpace(_ text: String.UTF8View) -> Bool {
    var previous = MarkupByte.newline
    for byte in text {
      switch byte {
      case MarkupByte.tab: return true
      case MarkupByte.space: if previous == MarkupByte.space || previous == MarkupByte.newline { return true }
      case MarkupByte.newline: if previous == MarkupByte.space { return true }
      default: break
      }
      previous = byte
    }
    return previous == MarkupByte.space
  }

  private static func opening(_ wrap: Wrap, _ isFragment: Bool) -> String {
    switch wrap {
    case .link(let address, _): "<a href=\"" + HTMLEscape.attribute(address) + "\">"
    case .date(let date, _):
      "<time datetime=\"" + (DateValue(date.start, minute: date.startMinute).text) + "\"" + (date.end == nil ? "" : " data-range=\"" + date.text + "\"") + ">"
    case .bold: "<strong>"
    case .italic: "<em>"
    case .strikethrough: "<s>"
    case .underline: "<u>"
    case .code: "<code>"
    case .color(let color): isFragment ? "<span style=\"color:" + HTMLColor.shades(of: color).text + "\">" : "<span class=\"folio-text-" + color.rawValue + "\">"
    case .highlight(let color):
      isFragment
        ? "<mark style=\"background-color:" + HTMLColor.shades(of: color).mark + "\">" : color == .yellow ? "<mark>" : "<mark class=\"folio-mark-" + color.rawValue + "\">"
    }
  }

  private static func closing(_ wrap: Wrap) -> String {
    switch wrap {
    case .link: "</a>"
    case .date: "</time>"
    case .bold: "</strong>"
    case .italic: "</em>"
    case .strikethrough: "</s>"
    case .underline: "</u>"
    case .code: "</code>"
    case .color: "</span>"
    case .highlight: "</mark>"
    }
  }
}
