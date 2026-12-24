import Foundation

struct MarkdownDefinition {
  let address: String
  let title: String?
}

/// What every line of one document shares.
struct MarkdownContext {
  let maker: BlockMaker
  let keepsLineBreaks: Bool
  var definitions = [String: MarkdownDefinition]()

  func content(of bytes: [UInt8]) -> InlineContent {
    var inlines = MarkdownInlines(bytes, self)
    return inlines.read()
  }
}

/// Reads the text of one block. Delimiters are matched by the CommonMark algorithm in time linear in the text; a style is kept as where it opens and closes, so no
/// nesting is ever too deep.
struct MarkdownInlines {
  private enum Substance {
    case none
    case source(Range<Int>)
    case literal(String)
    case code(String)
    case lineBreak(String)
    case image(address: String, alt: String)
  }

  private enum Event {
    case marks(TextMarks)
    case color(FolioColor)
    case highlight(FolioColor)
    case raised(Bool)
    case link(Int)
    case image(Int)
  }

  private struct Node {
    var substance: Substance
    var opens = [Event]()
    var closes = [Event]()
  }

  private struct Delimiter {
    let byte: UInt8
    let node: Int
    let length: Int
    var count: Int
    let opens: Bool
    let closes: Bool
    var previous: Int
    var next: Int
  }

  private struct Bracket {
    let node: Int
    let start: Int
    let isImage: Bool
    /// The last delimiter before it.
    let delimiter: Int
    var isActive = true
    var holdsBracket = false
  }

  private struct Link {
    let address: String
    var title: String?
  }

  private let bytes: [UInt8]
  private let context: MarkdownContext
  private var position = 0
  private var nodes = [Node]()
  private var delimiters = [Delimiter]()
  private var lastDelimiter = -1
  private var brackets = [Bracket]()
  private var links = [Link]()
  private var openTags = [HTMLTag: [(node: Int, events: [Event])]]()
  private var backticks: [Int: [Int]]?
  private var hasNoCommentEnd = false

  init(_ bytes: [UInt8], _ context: MarkdownContext) {
    self.bytes = bytes
    self.context = context
  }

  mutating func read() -> InlineContent {
    let special = Self.special
    let bytes = bytes
    let count = bytes.count
    while position < count {
      let start = position
      var index = start
      while index < count, !special[Int(bytes[index])] { index += 1 }
      if index > start {
        position = index
        nodes.append(Node(substance: .source(start..<index)))
      } else {
        readSpecial(bytes[index])
      }
    }
    matchDelimiters(above: -1)
    return assembled()
  }

  private static let special: [Bool] = {
    var table = [Bool](repeating: false, count: 256)
    for byte in "\n\\`*_~=[]!<&:@.$".utf8 { table[Int(byte)] = true }
    return table
  }()

  private mutating func readSpecial(_ byte: UInt8) {
    switch byte {
    case MarkupByte.newline: readLineBreak()
    case MarkupByte.backslash: readEscape()
    case MarkupByte.backtick: readCode()
    case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "="): readDelimiters(byte)
    case UInt8(ascii: "["): if !readWikiLink(embeds: false) { openBracket(isImage: false) }
    case UInt8(ascii: "!"):
      if position + 1 < bytes.count, bytes[position + 1] == UInt8(ascii: "[") {
        if !readWikiLink(embeds: true) { openBracket(isImage: true) }
      } else {
        addSource(1)
      }
    case UInt8(ascii: "]"): closeBracket()
    case UInt8(ascii: "<"): readAngle()
    case UInt8(ascii: "&"):
      if let reference = CharacterReference.read(at: position, in: bytes, limit: bytes.count) {
        nodes.append(Node(substance: .literal(reference.text)))
        position = reference.end
      } else {
        addSource(1)
      }
    case UInt8(ascii: "$"): readMath()
    default: if !readBareAddress(byte) { addSource(1) }
    }
  }

  private mutating func addSource(_ count: Int) {
    nodes.append(Node(substance: .source(position..<position + count)))
    position += count
  }

  // Breaks, escapes and code.

  private mutating func readLineBreak() {
    var isHard = false
    if let last = nodes.indices.last, case .source(let range) = nodes[last].substance {
      var end = range.upperBound
      while end > range.lowerBound, MarkupByte.isBlank(bytes[end - 1]) { end -= 1 }
      isHard = range.upperBound - end >= 2 && bytes[end..<range.upperBound].allSatisfy { $0 == MarkupByte.space }
      nodes[last].substance = .source(range.lowerBound..<end)
    }
    position += 1
    while position < bytes.count, MarkupByte.isBlank(bytes[position]) { position += 1 }
    nodes.append(Node(substance: .lineBreak(isHard || context.keepsLineBreaks ? "\n" : " ")))
  }

  private mutating func readEscape() {
    guard position + 1 < bytes.count else {
      addSource(1)
      return
    }
    let next = bytes[position + 1]
    if next == MarkupByte.newline {
      position += 2
      while position < bytes.count, MarkupByte.isBlank(bytes[position]) { position += 1 }
      nodes.append(Node(substance: .lineBreak("\n")))
    } else if MarkupByte.isPunctuation(next) {
      position += 1
      addSource(1)
    } else {
      addSource(1)
    }
  }

  private func run(of byte: UInt8, at start: Int) -> Int {
    var end = start
    while end < bytes.count, bytes[end] == byte { end += 1 }
    return end - start
  }

  private mutating func readCode() {
    let length = run(of: MarkupByte.backtick, at: position)
    let start = position + length
    guard let end = closingBackticks(length, after: start) else {
      addSource(length)
      return
    }
    var code = bytes[start..<end].map { $0 == MarkupByte.newline ? MarkupByte.space : $0 }
    if code.first == MarkupByte.space, code.last == MarkupByte.space, code.contains(where: { $0 != MarkupByte.space }) { code = Array(code.dropFirst().dropLast()) }
    nodes.append(Node(substance: .code(String(decoding: code, as: UTF8.self))))
    position = end + length
  }

  /// Where the next run of exactly this many backticks starts. All runs are found once, so that many unmatched ones cost no more than one.
  private mutating func closingBackticks(_ length: Int, after start: Int) -> Int? {
    if backticks == nil {
      var runs = [Int: [Int]]()
      var index = start - length
      while index < bytes.count {
        guard bytes[index] == MarkupByte.backtick else {
          index += 1
          continue
        }
        let count = run(of: MarkupByte.backtick, at: index)
        runs[count, default: []].append(index)
        index += count
      }
      backticks = runs.mapValues { $0.reversed() }
    }
    while let next = backticks?[length]?.last, next < start { backticks?[length]?.removeLast() }
    return backticks?[length]?.last
  }

  /// `$a_1$` as code, which keeps its backslashes and underscores. Prices stay text: only what holds a sign of a formula counts.
  private mutating func readMath() {
    let start = position + 1
    var index = start
    var isFormula = false
    while index < bytes.count, index - start < 1000, bytes[index] != UInt8(ascii: "$"), bytes[index] != MarkupByte.newline, bytes[index] != MarkupByte.backtick {
      if bytes[index] == MarkupByte.backslash {
        isFormula = true
        index += 1
      } else if bytes[index] == UInt8(ascii: "^") || bytes[index] == UInt8(ascii: "_") {
        isFormula = true
      }
      index += 1
    }
    guard isFormula, index < bytes.count, bytes[index] == UInt8(ascii: "$"), index > start, !MarkupByte.isWhitespace(bytes[start]), !MarkupByte.isWhitespace(bytes[index - 1]),
      index + 1 == bytes.count || !MarkupByte.isDigit(bytes[index + 1])
    else {
      addSource(1)
      return
    }
    nodes.append(Node(substance: .code(bytes.text(start..<index))))
    position = index + 1
  }

  // Emphasis.

  private mutating func readDelimiters(_ byte: UInt8) {
    let length = run(of: byte, at: position)
    let isUsable =
      switch byte {
      case UInt8(ascii: "~"): length <= 2
      case UInt8(ascii: "="): length == 2
      default: true
      }
    let flanks = MarkupNeighbor.flanks(byte, before: MarkupNeighbor(bytes.scalar(before: position)), after: MarkupNeighbor(bytes.scalar(at: position + length)))
    addSource(length)
    guard isUsable, flanks.opens || flanks.closes else { return }
    delimiters.append(
      Delimiter(byte: byte, node: nodes.count - 1, length: length, count: length, opens: flanks.opens, closes: flanks.closes, previous: lastDelimiter, next: -1))
    if lastDelimiter >= 0 { delimiters[lastDelimiter].next = delimiters.count - 1 }
    lastDelimiter = delimiters.count - 1
  }

  private mutating func remove(_ index: Int) {
    let entry = delimiters[index]
    if entry.previous >= 0 { delimiters[entry.previous].next = entry.next }
    if entry.next >= 0 { delimiters[entry.next].previous = entry.previous } else { lastDelimiter = entry.previous }
  }

  private mutating func matchDelimiters(above bottom: Int) {
    var floors = [Int: Int]()
    var current = lastDelimiter
    var closer = -1
    while current >= 0, current != bottom {
      closer = current
      current = delimiters[current].previous
    }
    while closer >= 0 {
      let end = delimiters[closer]
      guard end.closes else {
        closer = end.next
        continue
      }
      let isStrict = end.byte == UInt8(ascii: "~") || end.byte == UInt8(ascii: "=")
      let key = Int(end.byte) << 3 | (isStrict ? end.length : end.length % 3) << 1 | (end.opens ? 1 : 0)
      let floor = floors[key] ?? bottom
      var opener = end.previous
      while opener >= 0, opener != bottom, opener != floor, !matches(delimiters[opener], end, isStrict: isStrict) { opener = delimiters[opener].previous }
      guard opener >= 0, opener != bottom, opener != floor else {
        floors[key] = end.previous
        if !end.opens { remove(closer) }
        closer = end.next
        continue
      }
      let used = isStrict ? end.length : end.count >= 2 && delimiters[opener].count >= 2 ? 2 : 1
      let event: Event =
        switch end.byte {
        case UInt8(ascii: "~"): .marks(.strikethrough)
        case UInt8(ascii: "="): .highlight(.yellow)
        default: .marks(used == 2 ? .bold : .italic)
        }
      nodes[delimiters[opener].node].opens.append(event)
      nodes[end.node].closes.append(event)
      delimiters[opener].count -= used
      delimiters[closer].count -= used
      delimiters[opener].next = closer
      delimiters[closer].previous = opener
      shorten(opener)
      shorten(closer)
      if delimiters[opener].count == 0 { remove(opener) }
      if delimiters[closer].count == 0 {
        remove(closer)
        closer = delimiters[closer].next
      }
    }
    lastDelimiter = bottom
    if bottom >= 0 { delimiters[bottom].next = -1 }
  }

  private func matches(_ opener: Delimiter, _ closer: Delimiter, isStrict: Bool) -> Bool {
    guard opener.byte == closer.byte, opener.opens else { return false }
    if isStrict { return opener.length == closer.length }
    return !((closer.opens || opener.closes) && closer.length % 3 != 0 && (opener.length + closer.length) % 3 == 0)
  }

  /// Leaves only the delimiters of a run that found no partner as text.
  private mutating func shorten(_ index: Int) {
    let entry = delimiters[index]
    guard case .source(let range) = nodes[entry.node].substance else { return }
    nodes[entry.node].substance = entry.count == 0 ? .none : .source(range.lowerBound..<range.lowerBound + entry.count)
  }

  // Links and images.

  private mutating func openBracket(isImage: Bool) {
    addSource(isImage ? 2 : 1)
    if let last = brackets.indices.last { brackets[last].holdsBracket = true }
    brackets.append(Bracket(node: nodes.count - 1, start: position, isImage: isImage, delimiter: lastDelimiter))
  }

  private mutating func closeBracket() {
    let end = position
    addSource(1)
    guard let bracket = brackets.popLast(), bracket.isActive else { return }
    guard let link = linkAfter(bracket, end) else { return }
    links.append(link)
    let event: Event = bracket.isImage ? .image(links.count - 1) : .link(links.count - 1)
    nodes[bracket.node].substance = .none
    nodes[bracket.node].opens.append(event)
    nodes[nodes.count - 1] = Node(substance: .none)
    matchDelimiters(above: bracket.delimiter)
    nodes[nodes.count - 1].closes.append(event)
    guard !bracket.isImage else { return }
    for index in brackets.indices.reversed() where !brackets[index].isImage {
      if !brackets[index].isActive { break }
      brackets[index].isActive = false
    }
  }

  private mutating func linkAfter(_ bracket: Bracket, _ end: Int) -> Link? {
    if position < bytes.count, bytes[position] == UInt8(ascii: "(") {
      var scanner = MarkdownScanner(bytes, position + 1)
      scanner.skipWhitespace()
      if let address = scanner.address() {
        let hasSpace = scanner.skipWhitespace()
        let title = hasSpace ? scanner.title() : nil
        scanner.skipWhitespace()
        if scanner.take(UInt8(ascii: ")")) {
          position = scanner.position
          return Link(address: address, title: title)
        }
      }
    }
    guard !context.definitions.isEmpty else { return nil }
    var scanner = MarkdownScanner(bytes, position)
    var label = scanner.label()
    let next = label == nil ? position : scanner.position
    if label == nil || label?.isEmpty == true {
      guard !bracket.holdsBracket, end - bracket.start <= MarkdownScanner.longestLabel else { return nil }
      label = MarkdownScanner.normalized(bytes[bracket.start..<end])
    }
    guard let label, let definition = context.definitions[label] else { return nil }
    position = next
    return Link(address: definition.address, title: definition.title)
  }

  /// `[[Page]]`, `[[Page|label]]` and `![[picture.png]]`, when the resolver knows what is meant.
  private mutating func readWikiLink(embeds: Bool) -> Bool {
    let start = position + (embeds ? 3 : 2)
    guard start < bytes.count, bytes[start - 1] == UInt8(ascii: "[") else { return false }
    var end = start
    while end < bytes.count, bytes[end] != UInt8(ascii: "]"), bytes[end] != UInt8(ascii: "["), bytes[end] != MarkupByte.newline { end += 1 }
    guard end > start, end + 1 < bytes.count, bytes[end] == UInt8(ascii: "]"), bytes[end + 1] == UInt8(ascii: "]") else { return false }
    let words = bytes.text(start..<end).replacing("\\|", with: "|").split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    guard let name = words.first, !name.isEmpty else { return false }
    let maker = context.maker
    guard embeds ? maker.resolver.file(name) != nil || maker.resolver.target(name) != nil : maker.resolver.target(name) != nil || maker.resolver.file(name) != nil else {
      return false
    }
    let label = words.count > 1 && !words[1].isEmpty ? words[1] : name
    links.append(Link(address: name))
    let isPicture = embeds && maker.resolver.file(name) != nil
    let event: Event = isPicture ? .image(links.count - 1) : .link(links.count - 1)
    // An embed's label is a width, as in `![[picture.png|300]]`, more often than words.
    let isSize = isPicture && label.allSatisfy { $0.isNumber || $0 == "x" }
    nodes.append(Node(substance: .none, opens: [event]))
    nodes.append(Node(substance: isSize ? .none : .literal(label)))
    nodes.append(Node(substance: .none, closes: [event]))
    position = end + 2
    return true
  }

  // Addresses and HTML.

  private mutating func addLink(_ address: String, _ words: String) {
    links.append(Link(address: address))
    nodes.append(Node(substance: .none, opens: [.link(links.count - 1)]))
    nodes.append(Node(substance: .literal(words)))
    nodes.append(Node(substance: .none, closes: [.link(links.count - 1)]))
  }

  private mutating func readAngle() {
    if let end = MarkdownScanner.autolinkEnd(in: bytes, from: position) {
      let words = bytes.text(position + 1..<end - 1)
      addLink(MarkupAddress.scheme(of: words) == nil ? "mailto:" + words : words, words)
      position = end
      return
    }
    if MarkupByte.has("<!--", at: position, in: bytes) {
      let end = hasNoCommentEnd ? nil : MarkdownScanner.find("-->", in: bytes, from: position + 4)
      hasNoCommentEnd = end == nil
      addSource(end.map { $0 + 3 - position } ?? 1)
      return
    }
    guard let tag = HTMLTokens.strictTag(at: position, in: bytes) else {
      addSource(1)
      return
    }
    let start = position
    addSource(tag.end - position)
    apply(tag, start: start)
  }

  /// A tag that is understood becomes what it means; its words stay in the text until its partner is found, so a lone one is seen as it was written.
  private mutating func apply(_ tag: HTMLTagToken, start: Int) {
    let node = nodes.count - 1
    switch (tag.tag, tag.isEnd) {
    case (.br, _): nodes[node].substance = .literal("\n")
    case (.wbr, _): nodes[node].substance = .none
    case (.img, false):
      guard let address = tag["src"], !address.isEmpty else { return }
      nodes[node].substance = .image(address: address, alt: tag["alt"] ?? "")
    case (let name, true):
      guard let opener = openTags[name]?.popLast() else { return }
      nodes[opener.node].substance = .none
      nodes[opener.node].opens += opener.events
      nodes[node].substance = .none
      nodes[node].closes += opener.events
    case (let name, false):
      guard name.isInline, !tag.isSelfClosing else { return }
      openTags[name, default: []].append((node, events(of: tag)))
    }
  }

  private mutating func events(of tag: HTMLTagToken) -> [Event] {
    let effect = HTMLEffect(of: tag)
    var events = [Event]()
    if !effect.adds.isEmpty { events.append(.marks(effect.adds)) }
    if case .some(.some(let color)) = effect.color { events.append(.color(color)) }
    if case .some(.some(let color)) = effect.highlight { events.append(.highlight(color)) }
    if let raised = tag.tag == .sup ? true : tag.tag == .sub ? false : nil { events.append(.raised(raised)) }
    if tag.tag == .a, let address = tag["href"], !address.isEmpty {
      links.append(Link(address: address))
      events.append(.link(links.count - 1))
    }
    return events
  }

  /// A web or mail address without any markup around it, as GitHub links it.
  private mutating func readBareAddress(_ byte: UInt8) -> Bool {
    let marked = delimiters.last?.node ?? -1
    var first = nodes.count
    var floor = position
    while first - 1 > marked, case .source(let range) = nodes[first - 1].substance, range.upperBound == floor, nodes[first - 1].opens.isEmpty, nodes[first - 1].closes.isEmpty,
      brackets.last.map({ $0.node != first - 1 }) ?? true
    {
      first -= 1
      floor = range.lowerBound
      if byte != UInt8(ascii: "@") || nodes.count - first > 64 { break }
    }
    guard floor < position, let found = MarkdownScanner.bareAddress(at: position, byte, after: floor, in: bytes, stopsAtBracket: !brackets.isEmpty) else { return false }
    while case .source(let range)? = nodes.last?.substance, range.upperBound > found.range.lowerBound {
      nodes.removeLast()
      if range.lowerBound < found.range.lowerBound { nodes.append(Node(substance: .source(range.lowerBound..<found.range.lowerBound))) }
    }
    let words = MarkdownScanner(bytes, position).unescaped(found.range)
    addLink(found.prefix + words, words)
    position = found.range.upperBound
    return true
  }

  // Assembly.

  private struct Capture {
    let link: Int
    let isImage: Bool
    var content = InlineContent()
  }

  private func assembled() -> InlineContent {
    var content = InlineContent()
    var captures = [Capture]()
    var counts = [Int: Int]()
    var colors = [FolioColor]()
    var highlights = [FolioColor]()
    var scripts = [Bool]()
    var openLinks = [Int]()
    var style = InlineStyle.plain

    func add(_ change: (inout InlineContent) -> Void) {
      if captures.isEmpty { change(&content) } else { change(&captures[captures.count - 1].content) }
    }
    func count(_ marks: TextMarks, _ step: Int) {
      for bit in 0..<5 where marks.contains(TextMarks(rawValue: 1 << bit)) {
        counts[bit, default: 0] += step
        if counts[bit, default: 0] > 0 { style.marks.insert(TextMarks(rawValue: 1 << bit)) } else { style.marks.remove(TextMarks(rawValue: 1 << bit)) }
      }
    }

    for node in nodes {
      for event in node.closes {
        switch event {
        case .marks(let marks): count(marks, -1)
        case .color:
          colors.removeLast()
          style.color = colors.last
        case .highlight:
          highlights.removeLast()
          style.highlight = highlights.last
        case .raised: scripts.removeLast()
        case .link(let index):
          openLinks.removeAll { $0 == index }
          if openLinks.isEmpty { style.target = nil }
          guard let last = captures.last, last.link == index, !last.isImage else { continue }
          captures.removeLast()
          add { close(last, into: &$0, style) }
        case .image(let index):
          guard let last = captures.last, last.link == index else { continue }
          captures.removeLast()
          add { close(last, into: &$0, style) }
        }
      }
      switch node.substance {
      case .none: break
      case .source(let range): add { $0.append(scripts.last.map { SmallText.text(bytes.text(range), raised: $0) } ?? bytes.text(range), style) }
      case .literal(let text): add { text == "\n" ? $0.appendBreak(text, style) : $0.append(text, style) }
      case .code(let text): add { $0.append(text, InlineStyle(marks: style.marks.union(.code), color: style.color, highlight: style.highlight, target: style.target)) }
      case .lineBreak(let text): add { $0.appendBreak(text, style) }
      case .image(let address, let alt): add { addImage(address, RichText(alt), into: &$0, style) }
      }
      for event in node.opens {
        switch event {
        case .marks(let marks): count(marks, 1)
        case .color(let color):
          colors.append(color)
          style.color = color
        case .highlight(let color):
          highlights.append(color)
          style.highlight = color
        case .raised(let isRaised): scripts.append(isRaised)
        case .image(let index): captures.append(Capture(link: index, isImage: true))
        case .link(let index):
          openLinks.append(index)
          guard openLinks.count == 1 else { continue }
          if case .target(.url(let address)) = context.maker.meaning(of: links[index].address) { style.target = .url(address) }
          captures.append(Capture(link: index, isImage: false))
        }
      }
    }
    while let last = captures.popLast() { add { $0.append(last.content) } }
    return content
  }

  private func close(_ capture: Capture, into content: inout InlineContent, _ style: InlineStyle) {
    let address = links[capture.link].address
    guard !capture.isImage else {
      addImage(address, capture.content.split().text, into: &content, style)
      return
    }
    content.append(capture.content, linkedTo: address, context.maker, style)
  }

  private func addImage(_ address: String, _ caption: RichText, into content: inout InlineContent, _ style: InlineStyle) {
    content.append(image: address, file: context.maker.file(at: address), caption: caption, context.maker, style)
  }
}
