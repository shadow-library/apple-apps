import Foundation

/// Writes styled text as Markdown. What Markdown's signs cannot say where they stand, such as bold that ends within a word after a full stop, is written with the
/// HTML tag that means the same, so that reading the text again always gives the same styles.
struct MarkdownInlineWriter {
  enum Place {
    /// Lines of their own, where a sign at the start of one could begin another block.
    case paragraph(isItem: Bool)
    /// The same below a line that is there already.
    case continuation
    /// One line, whose breaks are `<br>`.
    case heading
    /// The words of a link around it.
    case label
    case cell
    /// Inside a `summary` element, where some programs read HTML and others Markdown: written so that both see the same.
    case tag
  }

  private enum Wrap: Hashable {
    /// A mention is a link of its own, whatever stands beside it.
    case link(String, mention: Int?)
    case bold
    case italic
    case strikethrough
    case highlight
    case underline

    var tag: String {
      switch self {
      case .link: "a"
      case .bold: "strong"
      case .italic: "em"
      case .strikethrough: "del"
      case .highlight: "mark"
      case .underline: "u"
      }
    }

    /// Whether white space at its edge keeps it from being read, and shows nothing of it anyway.
    var needsWords: Bool {
      switch self {
      case .link, .underline: false
      default: true
      }
    }
  }

  private struct Piece {
    var text: String
    var wraps: [Wrap]
    var isCode = false
    /// Written as it is, such as an address in angle brackets.
    var isRaw = false

    var isBlank: Bool { !isCode && text.utf8.allSatisfy { MarkupByte.isWhitespace($0) } }
  }

  private struct Token {
    var text: String
    var pair: Int?
    var isOpening = false
  }

  /// Which signs in the plain words could meet a partner. One that cannot is left alone.
  private struct Risks {
    var stars = false
    var underscores = false
    var tildes = false
    var equals = false
    var link = false
    var angle = false
    var dollar = false
  }

  private let links: MarkupLinks
  private let place: Place
  private var risks = Risks()
  private var isLineStart = true
  private var isFirstLine = true
  private var offset = 0
  private var content = 0..<0

  static func text(_ text: RichText, in place: Place, _ links: MarkupLinks) -> String {
    var writer = MarkdownInlineWriter(links: links, place: place)
    return writer.write(text)
  }

  private init(links: MarkupLinks, place: Place) {
    self.links = links
    self.place = place
  }

  private var isTag: Bool { if case .tag = place { true } else { false } }
  private var isLabel: Bool { if case .label = place { true } else { false } }
  private var isCell: Bool { if case .cell = place { true } else { false } }
  private var isParagraph: Bool {
    switch place {
    case .paragraph, .continuation: true
    case .heading, .label, .cell, .tag: false
    }
  }

  private mutating func write(_ text: RichText) -> String {
    let pieces = pieces(of: text)
    let all = pieces.flatMap { $0.isCode ? Array(repeating: UInt8(ascii: "x"), count: $0.text.utf8.count) : Array($0.text.utf8) }
    guard let first = all.firstIndex(where: { !MarkupByte.isWhitespace($0) }), let last = all.lastIndex(where: { !MarkupByte.isWhitespace($0) }) else {
      // Lines without words: one break more than there are, since a break alone stands for an empty line.
      let breaks = all.count { $0 == MarkupByte.newline }
      return breaks == 0 ? "" : String(repeating: "<br>", count: breaks + 1)
    }
    content = first..<last + 1
    risks = Self.risks(in: pieces)
    let nesting = InlineNesting(pieces.map(\.wraps))
    var tokens = [Token]()
    for (index, piece) in pieces.enumerated() {
      add(nesting.steps[index], nesting, to: &tokens)
      let isNearLink = index + 1 < pieces.count && nesting.steps[index + 1].opens.contains { nesting.wraps[$0].tag == "a" }
      let isInLink = isLabel || piece.wraps.contains { $0.tag == "a" }
      if piece.isRaw {
        tokens.append(Token(text: piece.text))
        isLineStart = false
        offset += piece.text.utf8.count
      } else if piece.isCode {
        tokens.append(Token(text: code(piece.text)))
      } else {
        tokens.append(Token(text: escaped(Array(piece.text.utf8), isInLink: isInLink, isNearLink: isNearLink, isLast: index == pieces.count - 1)))
      }
    }
    add(nesting.steps[pieces.count], nesting, to: &tokens)
    if !isTag { settle(&tokens, nesting) }
    let result = tokens.map(\.text).joined()
    return isCell ? result.replacingSigns { $0 == UInt8(ascii: "|") ? "\\|" : nil } : result
  }

  private mutating func add(_ step: InlineNesting<Wrap>.Step, _ nesting: InlineNesting<Wrap>, to tokens: inout [Token]) {
    for pair in step.closes { tokens.append(Token(text: Self.sign(nesting.wraps[pair], isTag: isTag, isOpening: false), pair: pair)) }
    for pair in step.opens { tokens.append(Token(text: Self.sign(nesting.wraps[pair], isTag: isTag, isOpening: true), pair: pair, isOpening: true)) }
    if !step.opens.isEmpty { isLineStart = false }
  }

  // Pieces.

  private func pieces(of text: RichText) -> [Piece] {
    var pieces = [Piece]()
    for (index, span) in text.spans.enumerated() {
      var words = span.text.withPlainBreaks
      var wraps = [Wrap]()
      switch span.style.target {
      case .url(let address): if !address.isEmpty, MarkupAddress.isAllowed(address) { wraps.append(.link(address, mention: nil)) }
      case .page(let page): mention(links.page(page, nil), index, &words, &wraps)
      case .block(let page, let block): mention(links.page(page, block), index, &words, &wraps)
      case .date(let date): words = links.date(date, words)
      case nil: break
      }
      let marks = span.style.marks
      if marks.contains(.bold) { wraps.append(.bold) }
      if marks.contains(.italic) { wraps.append(.italic) }
      if marks.contains(.strikethrough) { wraps.append(.strikethrough) }
      if span.style.highlight != nil { wraps.append(.highlight) }
      if marks.contains(.underline) { wraps.append(.underline) }
      if marks.contains(.code) || !wraps.contains(where: \.needsWords) {
        Self.append(Piece(text: words, wraps: wraps, isCode: marks.contains(.code)), to: &pieces)
        continue
      }
      let bytes = Array(words.utf8)
      // A space that carries an accent is a sign to be seen.
      func isBlank(_ character: Character) -> Bool { character.utf8.count == 1 && character.isWhitespace }
      let start = words.prefix(while: isBlank).utf8.count
      let end = bytes.count - words.reversed().prefix(while: isBlank).count
      for range in [0..<start, start..<max(end, start), max(end, start)..<bytes.count] where !range.isEmpty { pieces.append(Piece(text: bytes.text(range), wraps: wraps)) }
    }
    Self.dropBlankEdges(&pieces)
    var result = [Piece]()
    for piece in pieces { Self.append(piece, to: &result) }
    if !isTag { useAddresses(&result) }
    return result
  }

  private func mention(_ link: MarkupLink?, _ index: Int, _ words: inout String, _ wraps: inout [Wrap]) {
    if let title = link?.title, !title.isEmpty { words = title }
    if let address = link?.address, !address.isEmpty { wraps.append(.link(address, mention: index)) }
  }

  private static func append(_ piece: Piece, to pieces: inout [Piece]) {
    guard !piece.text.isEmpty else { return }
    if let last = pieces.indices.last, pieces[last].wraps == piece.wraps, pieces[last].isCode == piece.isCode { pieces[last].text += piece.text } else { pieces.append(piece) }
  }

  private static func dropBlankEdges(_ pieces: inout [Piece]) {
    func drop(at index: Int, beside neighbor: Int) {
      let around = pieces.indices.contains(neighbor) ? pieces[neighbor].wraps : []
      pieces[index].wraps = pieces[index].wraps.filter { !$0.needsWords || around.contains($0) }
    }
    for index in pieces.indices where pieces[index].isBlank { drop(at: index, beside: index - 1) }
    for index in pieces.indices.reversed() where pieces[index].isBlank { drop(at: index, beside: index + 1) }
  }

  /// A link whose words are its address is written as `<address>`.
  private func useAddresses(_ pieces: inout [Piece]) {
    for index in pieces.indices where !pieces[index].isCode {
      guard case .link(let address, mention: nil)? = pieces[index].wraps.first, pieces[index].text == address, address.utf8.count < 2000,
        index == 0 || pieces[index - 1].wraps.first != pieces[index].wraps[0], index + 1 == pieces.count || pieces[index + 1].wraps.first != pieces[index].wraps[0]
      else { continue }
      let text = "<" + address + ">"
      guard MarkdownScanner.autolinkEnd(in: Array(text.utf8), from: 0) == text.utf8.count else { continue }
      pieces[index].text = text
      pieces[index].isRaw = true
      pieces[index].wraps.removeFirst()
    }
  }

  // Signs.

  private static func sign(_ wrap: Wrap, isTag: Bool, isOpening: Bool) -> String {
    if case .link(let address, _) = wrap {
      if isTag { return isOpening ? "<a href=\"" + HTMLEscape.attribute(address) + "\">" : "</a>" }
      return isOpening ? "[" : "](" + destination(address) + ")"
    }
    guard !isTag else { return isOpening ? "<" + wrap.tag + ">" : "</" + wrap.tag + ">" }
    switch wrap {
    case .bold: return "**"
    case .italic: return "_"
    case .strikethrough: return "~~"
    case .highlight: return "=="
    case .underline, .link: return isOpening ? "<" + wrap.tag + ">" : "</" + wrap.tag + ">"
    }
  }

  /// Replaces every sign that would not be read as one where it stands.
  private func settle(_ tokens: inout [Token], _ nesting: InlineNesting<Wrap>) {
    var places = [(opening: Int, closing: Int)](repeating: (0, 0), count: nesting.wraps.count)
    for (index, token) in tokens.enumerated() {
      guard let pair = token.pair else { continue }
      if token.isOpening { places[pair].opening = index } else { places[pair].closing = index }
    }
    let hasBold = nesting.wraps.contains(.bold)
    func neighbor(before index: Int) -> Unicode.Scalar? { tokens[..<index].last { !$0.text.isEmpty }?.text.unicodeScalars.last }
    func neighbor(after index: Int) -> Unicode.Scalar? { tokens[(index + 1)...].first { !$0.text.isEmpty }?.text.unicodeScalars.first }
    for (pair, wrap) in nesting.wraps.enumerated() {
      let (opening, closing) = places[pair]
      func isRead(_ byte: UInt8) -> Bool {
        let around = [neighbor(before: opening), neighbor(after: opening), neighbor(before: closing), neighbor(after: closing)]
        guard !around.contains(Unicode.Scalar(byte)) else { return false }
        return Self.flanks(byte, around[0], around[1]).allSatisfy(\.opens) && Self.flanks(byte, around[2], around[3]).allSatisfy(\.closes)
      }
      var signs: (String, String)?
      switch wrap {
      case .link, .underline: continue
      case .bold: signs = isRead(UInt8(ascii: "*")) ? ("**", "**") : nil
      case .strikethrough: signs = isRead(UInt8(ascii: "~")) ? ("~~", "~~") : nil
      case .highlight: signs = isRead(UInt8(ascii: "=")) ? ("==", "==") : nil
      case .italic: signs = isRead(UInt8(ascii: "_")) ? ("_", "_") : !hasBold && isRead(UInt8(ascii: "*")) ? ("*", "*") : nil
      }
      let (start, end) = signs ?? ("<" + wrap.tag + ">", "</" + wrap.tag + ">")
      tokens[opening].text = start
      tokens[closing].text = end
    }
  }

  private static func flanks(_ byte: UInt8, _ before: Unicode.Scalar?, _ after: Unicode.Scalar?) -> [(opens: Bool, closes: Bool)] {
    MarkupNeighbor.readings(of: before).flatMap { before in MarkupNeighbor.readings(of: after).map { MarkupNeighbor.flanks(byte, before: before, after: $0) } }
  }

  static func destination(_ address: String) -> String {
    let bytes = Array(address.utf8)
    var depth = 0
    var isBare = !bytes.isEmpty
    for byte in bytes {
      if byte <= 0x20 || byte == 0x7F || byte == UInt8(ascii: "<") || byte == UInt8(ascii: ">") || byte == MarkupByte.backslash { isBare = false }
      if byte == UInt8(ascii: "(") { depth += 1 }
      if byte == UInt8(ascii: ")") { depth -= 1 }
      if depth < 0 || depth > 8 { isBare = false }
    }
    if depth != 0 { isBare = false }
    var result = [UInt8]()
    for (index, byte) in bytes.enumerated() {
      switch byte {
      case UInt8(ascii: "&") where CharacterReference.read(at: index, in: bytes, limit: bytes.count) != nil: result += Array("&amp;".utf8)
      case MarkupByte.newline, 0x0D: result += Array((byte == 0x0D ? "%0D" : "%0A").utf8)
      case UInt8(ascii: "<"), UInt8(ascii: ">"), MarkupByte.backslash: result += [MarkupByte.backslash, byte]
      default: result.append(byte)
      }
    }
    let text = String(decoding: result, as: UTF8.self)
    return isBare ? text : "<" + text + ">"
  }

  private mutating func code(_ text: String) -> String {
    let bytes = Array(text.utf8)
    offset += bytes.count
    isLineStart = false
    var runs = Set<Int>()
    var run = 0
    for byte in bytes + [MarkupByte.newline] {
      if byte == MarkupByte.backtick {
        run += 1
      } else {
        if run > 0 { runs.insert(run) }
        run = 0
      }
    }
    // Code between backticks can hold no line break, and in a table no backslash before a bar.
    if isTag || bytes.contains(MarkupByte.newline) || (isCell && MarkdownScanner.find("\\|", in: bytes, from: 0) != nil) {
      let saved = (risks, isLineStart, offset)
      risks = Risks(stars: true, underscores: true, tildes: true, equals: true, link: true, angle: true, dollar: true)
      defer { (risks, isLineStart, offset) = saved }
      offset = content.lowerBound
      let words = escaped(bytes, isInLink: true, isNearLink: false, isLast: false)
      return "<code>" + words + "</code>"
    }
    let fence = String(repeating: "`", count: (1...).first { !runs.contains($0) } ?? 1)
    let isPadded =
      bytes.first == MarkupByte.backtick || bytes.last == MarkupByte.backtick
      || (bytes.first == MarkupByte.space && bytes.last == MarkupByte.space && bytes.contains { $0 != MarkupByte.space })
    return fence + (isPadded ? " " + text + " " : text) + fence
  }

  // Words.

  private static func risks(in pieces: [Piece]) -> Risks {
    let words = pieces.lazy.filter { !$0.isCode && !$0.isRaw }.map(\.text)
    let bytes = Array(words.joined(separator: "\u{1}").utf8)
    var runs = [UInt8: Int]()
    var hasSigns = false
    var index = 0
    var dollars = 0
    while index < bytes.count {
      let byte = bytes[index]
      let start = index
      index += 1
      switch byte {
      case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "="):
        while index < bytes.count, bytes[index] == byte { index += 1 }
        if byte != UInt8(ascii: "=") || index - start == 2 { runs[byte, default: 0] += 1 }
        hasSigns = true
      case MarkupByte.backslash, UInt8(ascii: "^"), MarkupByte.backtick, UInt8(ascii: "["), UInt8(ascii: "<"), UInt8(ascii: "&"): hasSigns = true
      case UInt8(ascii: "$"): dollars += 1
      default: break
      }
    }
    let wraps = Set(pieces.flatMap(\.wraps))
    let hasItalic = wraps.contains(.italic)
    return Risks(
      stars: hasItalic || wraps.contains(.bold) || runs[UInt8(ascii: "*"), default: 0] > 1, underscores: hasItalic || runs[UInt8(ascii: "_"), default: 0] > 1,
      tildes: wraps.contains(.strikethrough) || runs[UInt8(ascii: "~"), default: 0] > 1, equals: wraps.contains(.highlight) || runs[UInt8(ascii: "="), default: 0] > 1,
      link: words.joined().contains("]("), angle: !wraps.isEmpty || pieces.contains { $0.text.utf8.contains(UInt8(ascii: ">")) },
      dollar: dollars > 1 && (hasSigns || !wraps.isEmpty))
  }

  private mutating func escaped(_ bytes: [UInt8], isInLink: Bool, isNearLink: Bool, isLast: Bool) -> String {
    var result = [UInt8]()
    result.reserveCapacity(bytes.count + 16)
    var forced = -1
    var index = 0
    func escape(_ byte: UInt8) {
      if isTag {
        result += Array((byte == UInt8(ascii: "<") ? "&lt;" : byte == UInt8(ascii: "&") ? "&amp;" : "&#\(byte);").utf8)
      } else {
        result += [MarkupByte.backslash, byte]
      }
    }
    var addresses = (isTag || isInLink ? [] : Self.addresses(in: bytes))[...]
    var addressStart = 0
    // Some programs show the backslashes within an address, so one that needs any stands in angle brackets.
    func closeAddress() {
      guard let address = addresses.first else { return }
      if index == address.lowerBound { addressStart = result.count }
      guard index >= address.upperBound else { return }
      addresses.removeFirst()
      let whole = [UInt8(ascii: "<")] + bytes[address.lowerBound..<index] + [UInt8(ascii: ">")]
      if result.count - addressStart > index - address.lowerBound, MarkdownScanner.autolinkEnd(in: whole, from: 0) == whole.count {
        result.replaceSubrange(addressStart..., with: whole)
      }
    }
    while index < bytes.count {
      closeAddress()
      let byte = bytes[index]
      let isInside = content.contains(offset)
      if byte == MarkupByte.newline {
        if isParagraph, isInside { result += [MarkupByte.backslash, MarkupByte.newline] } else { result += Array("<br>".utf8) }
        isLineStart = isInside
        if isInside { isFirstLine = false }
        index += 1
        offset += 1
        continue
      }
      if !isInside || (isLineStart && MarkupByte.isBlank(byte)) {
        index += 1
        offset += 1
        continue
      }
      if isLineStart {
        isLineStart = false
        switch place {
        case .paragraph(let isItem): forced = Self.blockSign(in: bytes, at: index, isFirstLine: isFirstLine, isItem: isItem) ?? -1
        case .continuation: forced = Self.blockSign(in: bytes, at: index, isFirstLine: false, isItem: false) ?? -1
        case .heading, .label, .cell, .tag: break
        }
      }
      var end = index + 1
      var needsEscape = index == forced
      let next = end < bytes.count ? bytes[end] : nil
      switch byte {
      case MarkupByte.backslash: needsEscape = next.map { MarkupByte.isPunctuation($0) || $0 == MarkupByte.newline } ?? true
      case MarkupByte.backtick: needsEscape = true
      case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "="):
        while end < bytes.count, bytes[end] == byte { end += 1 }
        if needsEscape || (hasRisk(byte) && !standsAlone(byte, in: bytes, index..<end)) { for _ in index..<end { escape(byte) } } else { result += bytes[index..<end] }
        offset += end - index
        index = end
        continue
      case UInt8(ascii: "["): needsEscape = needsEscape || isInLink || risks.link || next == byte
      case UInt8(ascii: "]"): needsEscape = isInLink
      case UInt8(ascii: "!"): needsEscape = next == nil && isNearLink
      case UInt8(ascii: "<"): needsEscape = needsEscape || isTag || (Self.startsTag(next) && (risks.angle || next == nil))
      case UInt8(ascii: ">"): needsEscape = needsEscape || isTag
      case UInt8(ascii: "&"): needsEscape = isTag || CharacterReference.read(at: index, in: bytes, limit: bytes.count) != nil
      case UInt8(ascii: "$"): needsEscape = needsEscape || risks.dollar
      case UInt8(ascii: "#"):
        if case .heading = place, isLast, index == 0 || MarkupByte.isBlank(bytes[index - 1]), bytes[index...].allSatisfy({ $0 == byte || MarkupByte.isWhitespace($0) }) {
          needsEscape = true
        }
      default: break
      }
      if needsEscape { escape(byte) } else { result.append(byte) }
      index = end
      offset += 1
    }
    closeAddress()
    return String(decoding: result, as: UTF8.self)
  }

  /// The web addresses a reader finds in plain words.
  private static func addresses(in bytes: [UInt8]) -> [Range<Int>] {
    var ranges = [Range<Int>]()
    var index = 0
    while let colon = MarkdownScanner.find("://", in: bytes, from: index) {
      let found = MarkdownScanner.bareAddress(at: colon, UInt8(ascii: ":"), after: index, in: bytes, stopsAtBracket: false)
      if let found { ranges.append(found.range) }
      index = found?.range.upperBound ?? colon + 3
    }
    return ranges
  }

  private func hasRisk(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "*"): risks.stars
    case UInt8(ascii: "_"): risks.underscores
    case UInt8(ascii: "~"): risks.tildes
    default: risks.equals
    }
  }

  private static func startsTag(_ next: UInt8?) -> Bool {
    guard let next else { return true }
    return MarkupByte.isLetter(next) || next == UInt8(ascii: "/") || next == UInt8(ascii: "!") || next == UInt8(ascii: "?")
  }

  /// Whether what stands around a run keeps it from opening or closing anything. At the edge of the words that is not known, and a line break is written with signs.
  private func standsAlone(_ byte: UInt8, in bytes: [UInt8], _ run: Range<Int>) -> Bool {
    guard run.lowerBound > 0, run.upperBound < bytes.count else { return false }
    let before = !isParagraph && bytes[run.lowerBound - 1] == MarkupByte.newline ? ">" : bytes.scalar(before: run.lowerBound)
    let after = bytes[run.upperBound] == MarkupByte.newline ? "<" : bytes.scalar(at: run.upperBound)
    return Self.flanks(byte, before, after).allSatisfy { !$0.opens && !$0.closes }
  }

  /// The offset of the sign that would make a line something other than text.
  private static func blockSign(in bytes: [UInt8], at start: Int, isFirstLine: Bool, isItem: Bool) -> Int? {
    let end = bytes[start...].firstIndex(of: MarkupByte.newline) ?? bytes.count
    let line = bytes[start..<end]
    let first = bytes[start]
    let run = line.prefix { $0 == first }.count
    func isGap(_ index: Int) -> Bool { index >= end || MarkupByte.isBlank(bytes[index]) }
    func holdsOnly(_ signs: StaticString) -> Bool { line.allSatisfy { byte in MarkupByte.isBlank(byte) || signs.description.utf8.contains(byte) } }
    switch first {
    case UInt8(ascii: "#"): return run <= 6 && isGap(start + run) ? start : nil
    case UInt8(ascii: ">"): return start
    case UInt8(ascii: "+"): return isGap(start + 1) ? start : nil
    case UInt8(ascii: "-"): return isGap(start + 1) || holdsOnly("-|:") ? start : nil
    case UInt8(ascii: "*"): return isGap(start + 1) || holdsOnly("*") ? start : nil
    case UInt8(ascii: "_"): return holdsOnly("_") ? start : nil
    case UInt8(ascii: "="): return !isFirstLine && holdsOnly("=") ? start : nil
    case UInt8(ascii: "|"), UInt8(ascii: ":"): return !isFirstLine && holdsOnly("-|:") ? start : nil
    case UInt8(ascii: "~"): return run >= 3 ? start : nil
    case UInt8(ascii: "$"): return run >= 2 ? start : nil
    case UInt8(ascii: "<"): return startsTag(start + 1 < end ? bytes[start + 1] : nil) ? start : nil
    case UInt8(ascii: "["):
      // GitHub reads a note's text wherever a line starts with its name.
      guard isFirstLine else { return start + 1 < end && bytes[start + 1] == UInt8(ascii: "^") ? start : nil }
      let isBox = isItem && line.count >= 3 && bytes[start + 2] == UInt8(ascii: "]") && isGap(start + 3)
      let isContents = ["[TOC]", "[_TOC_]"].contains(String(decoding: line, as: UTF8.self).uppercased().trimmingCharacters(in: .whitespaces))
      return isBox || isContents || bytes.text(start..<min(start + 2, end)) == "[!" || String(decoding: line, as: UTF8.self).contains("]:") ? start : nil
    case UInt8(ascii: "0")...UInt8(ascii: "9"):
      let digits = line.prefix { MarkupByte.isDigit($0) }.count
      let sign = start + digits
      guard digits <= 9, sign < end, bytes[sign] == UInt8(ascii: ".") || bytes[sign] == UInt8(ascii: ")"), isGap(sign + 1) else { return nil }
      return sign
    default: return nil
    }
  }
}
