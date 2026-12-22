import Foundation

struct LinkMatch {
  let label: Range<Int>
  let destination: String
  let end: Int
}

struct InlineParser {
  private static let maxFrames = 32
  private static let maxLabelDepth = 3
  private static let maxDestinationScan = 1_024
  private static let maxParenthesisDepth = 32

  private struct Frame {
    let marker: Unicode.Scalar
    var remaining: Int
    var runs: [InlineRun] = []
  }

  private let scalars: [Unicode.Scalar]
  private let depth: Int
  private let footnotes: [String: Int]
  private var index = 0
  private var text = String.UnicodeScalarView()
  private var frames = [Frame(marker: " ", remaining: 0)]
  private var closeOf: [Int: Int]
  private var failedBacktickLengths = Set<Int>()

  static func parse(_ source: String, footnotes: [String: Int] = [:], depth: Int = 0) -> [InlineRun] {
    var parser = InlineParser(scalars: Array(source.unicodeScalars), footnotes: footnotes, depth: depth)
    return parser.run()
  }

  private init(scalars: [Unicode.Scalar], footnotes: [String: Int], depth: Int) {
    self.scalars = scalars
    self.footnotes = footnotes
    self.depth = depth
    closeOf = Self.bracketPairs(in: scalars)
  }

  private static func bracketPairs(in scalars: [Unicode.Scalar]) -> [Int: Int] {
    var pairs = [Int: Int]()
    var open = [Int]()
    var position = 0
    while position < scalars.count {
      switch scalars[position] {
      case "\\": position += 1
      case "[": open.append(position)
      case "]": if let start = open.popLast() { pairs[start] = position }
      default: break
      }
      position += 1
    }
    return pairs
  }

  static func matchLink(in scalars: [Unicode.Scalar], bracketAt start: Int) -> LinkMatch? {
    guard scalars.indices.contains(start), scalars[start] == "[", let close = bracketPairs(in: scalars)[start] else { return nil }
    return destination(in: scalars, after: close, label: (start + 1)..<close)
  }

  private static func destination(in scalars: [Unicode.Scalar], after close: Int, label: Range<Int>) -> LinkMatch? {
    var position = close + 1
    guard position < scalars.count, scalars[position] == "(" else { return nil }
    position += 1
    let limit = min(scalars.count, position + maxDestinationScan)
    func skipSpaces() { while position < limit, scalars[position] == " " || scalars[position] == "\t" { position += 1 } }
    skipSpaces()
    var destination = String.UnicodeScalarView()
    if position < limit, scalars[position] == "<" {
      position += 1
      while position < limit, scalars[position] != ">", scalars[position] != "\n", scalars[position] != "<" {
        destination.append(scalars[position])
        position += 1
      }
      guard position < limit, scalars[position] == ">" else { return nil }
      position += 1
    } else {
      var parentheses = 0
      scan: while position < limit {
        let scalar = scalars[position]
        switch scalar {
        case " ", "\t", "\n": break scan
        case "\\" where position + 1 < limit:
          position += 1
          destination.append(scalars[position])
        case "(":
          parentheses += 1
          guard parentheses <= maxParenthesisDepth else { return nil }
          destination.append(scalar)
        case ")":
          if parentheses == 0 { break scan }
          parentheses -= 1
          destination.append(scalar)
        default: destination.append(scalar)
        }
        position += 1
      }
    }
    skipSpaces()
    if position < limit, let quote = Self.closingQuote(for: scalars[position]) {
      position += 1
      while position < limit, scalars[position] != quote, scalars[position] != "\n", quote != ")" || scalars[position] != "(" { position += 1 }
      guard position < limit else { return nil }
      position += 1
      skipSpaces()
    }
    guard position < limit, scalars[position] == ")" else { return nil }
    return LinkMatch(label: label, destination: String(destination), end: position + 1)
  }

  private static func closingQuote(for scalar: Unicode.Scalar) -> Unicode.Scalar? {
    switch scalar {
    case "\"": "\""
    case "'": "'"
    case "(": ")"
    default: nil
    }
  }

  private mutating func run() -> [InlineRun] {
    while index < scalars.count {
      let scalar = scalars[index]
      switch scalar {
      case "\\": escape()
      case "`": codeSpan()
      case "*", "_", "~": delimiter(scalar)
      case "[" where isFootnoteReference(), "<" where isAutolink(): break
      case "[": link(isImage: false)
      case "!" where index + 1 < scalars.count && scalars[index + 1] == "[": link(isImage: true)
      case "\n":
        flushText()
        frames[frames.count - 1].runs.append(.lineBreak)
        index += 1
      default:
        text.append(scalar)
        index += 1
      }
    }
    flushText()
    while frames.count > 1 { collapseTopFrame() }
    return Self.merged(frames[0].runs)
  }

  private mutating func flushText() {
    guard !text.isEmpty else { return }
    frames[frames.count - 1].runs.append(.text(String(text)))
    text = String.UnicodeScalarView()
  }

  private mutating func escape() {
    if index + 1 < scalars.count, scalars[index + 1].properties.generalCategory.isPunctuationOrSymbol, scalars[index + 1].isASCII {
      text.append(scalars[index + 1])
      index += 2
    } else {
      text.append("\\")
      index += 1
    }
  }

  private mutating func codeSpan() {
    var length = 0
    while index + length < scalars.count, scalars[index + length] == "`" { length += 1 }
    if !failedBacktickLengths.contains(length), let close = closingRun(of: length, from: index + length) {
      flushText()
      var content = String(String.UnicodeScalarView(scalars[(index + length)..<close])).replacingOccurrences(of: "\n", with: " ")
      if content.count > 2, content.hasPrefix(" "), content.hasSuffix(" "), !content.allSatisfy({ $0 == " " }) { content = String(content.dropFirst().dropLast()) }
      frames[frames.count - 1].runs.append(.code(content))
      index = close + length
      return
    }
    failedBacktickLengths.insert(length)
    text.append(contentsOf: scalars[index..<(index + length)])
    index += length
  }

  private func closingRun(of length: Int, from start: Int) -> Int? {
    var position = start
    while position < scalars.count {
      guard scalars[position] == "`" else {
        position += 1
        continue
      }
      var run = 0
      while position + run < scalars.count, scalars[position + run] == "`" { run += 1 }
      if run == length { return position }
      position += run
    }
    return nil
  }

  private mutating func isFootnoteReference() -> Bool {
    guard !footnotes.isEmpty, index + 1 < scalars.count, scalars[index + 1] == "^", let close = closeOf[index], close - index <= BlockParser.maxFootnoteLabel + 2 else {
      return false
    }
    guard let number = footnotes[String(String.UnicodeScalarView(scalars[(index + 2)..<close]))] else { return false }
    flushText()
    frames[frames.count - 1].runs.append(.footnote(number: number))
    index = close + 1
    return true
  }

  private mutating func isAutolink() -> Bool {
    guard depth == 0 else { return false }
    let limit = min(scalars.count, index + Self.maxDestinationScan)
    guard let close = scalars[index..<limit].firstIndex(where: { $0 == ">" || $0.properties.isWhitespace }), scalars[close] == ">" else { return false }
    let address = String(String.UnicodeScalarView(scalars[(index + 1)..<close]))
    guard ["http://", "https://"].contains(where: { address.lowercased().hasPrefix($0) }), !address.contains("<") else { return false }
    flushText()
    frames[frames.count - 1].runs.append(.link([.text(address)], LinkTarget.classify(address)))
    index = close + 1
    return true
  }

  private mutating func link(isImage: Bool) {
    let open = isImage ? index + 1 : index
    guard let close = closeOf[open], let match = Self.destination(in: scalars, after: close, label: (open + 1)..<close) else {
      text.append(scalars[index])
      index += 1
      return
    }
    index = match.end
    guard depth < Self.maxLabelDepth else {
      text.append(contentsOf: scalars[match.label])
      return
    }
    flushText()
    let label = Self.parse(String(String.UnicodeScalarView(scalars[match.label])), footnotes: footnotes, depth: depth + 1)
    if isImage {
      text.append(contentsOf: label.plainText.unicodeScalars)
    } else if !label.isEmpty {
      frames[frames.count - 1].runs.append(.link(label, LinkTarget.classify(match.destination)))
    }
  }

  private mutating func delimiter(_ marker: Unicode.Scalar) {
    var length = 0
    while index + length < scalars.count, scalars[index + length] == marker { length += 1 }
    guard marker != "~" || length == 2 else {
      text.append(contentsOf: repeatElement(marker, count: length))
      index += length
      return
    }
    let before = index > 0 ? scalars[index - 1] : nil
    let after = index + length < scalars.count ? scalars[index + length] : nil
    let canOpen = Self.canOpen(marker, before: before, after: after)
    let canClose = Self.canClose(marker, before: before, after: after)
    index += length
    var remaining = length
    if canClose { remaining = close(marker, count: remaining) }
    guard remaining > 0 else { return }
    guard canOpen, frames.count < Self.maxFrames else {
      text.append(contentsOf: repeatElement(marker, count: remaining))
      return
    }
    flushText()
    frames.append(Frame(marker: marker, remaining: remaining))
  }

  private mutating func close(_ marker: Unicode.Scalar, count: Int) -> Int {
    var remaining = count
    while remaining > 0, let position = frames.lastIndex(where: { $0.marker == marker }), position > 0 {
      flushText()
      while frames.count - 1 > position { collapseTopFrame() }
      var frame = frames[position]
      let used = remaining >= 2 && frame.remaining >= 2 ? 2 : 1
      let runs = Self.merged(frame.runs)
      let node: InlineRun = marker == "~" ? .strikethrough(runs) : used == 2 ? .strong(runs) : .emphasis(runs)
      frame.runs = [node]
      frame.remaining -= used
      remaining -= used
      if frame.remaining == 0 {
        frames.removeLast()
        frames[frames.count - 1].runs.append(contentsOf: frame.runs)
      } else {
        frames[position] = frame
      }
    }
    return remaining
  }

  private mutating func collapseTopFrame() {
    let frame = frames.removeLast()
    frames[frames.count - 1].runs.append(.text(String(repeating: String(frame.marker), count: frame.remaining)))
    frames[frames.count - 1].runs.append(contentsOf: frame.runs)
  }

  private static func canOpen(_ marker: Unicode.Scalar, before: Unicode.Scalar?, after: Unicode.Scalar?) -> Bool {
    guard let after, !after.properties.isWhitespace else { return false }
    guard marker != "*", let before else { return true }
    return !isWordScalar(before)
  }

  private static func canClose(_ marker: Unicode.Scalar, before: Unicode.Scalar?, after: Unicode.Scalar?) -> Bool {
    guard let before, !before.properties.isWhitespace else { return false }
    guard marker != "*", let after else { return true }
    return !isWordScalar(after)
  }

  private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
    scalar.properties.isAlphabetic || scalar.properties.numericType != nil
  }

  private static func merged(_ runs: [InlineRun]) -> [InlineRun] {
    var result = [InlineRun]()
    var pending = ""
    for run in runs {
      if case .text(let next) = run {
        pending.append(next)
        continue
      }
      if !pending.isEmpty { result.append(.text(pending)) }
      pending = ""
      result.append(run)
    }
    if !pending.isEmpty { result.append(.text(pending)) }
    return result
  }
}

extension Unicode.GeneralCategory {
  fileprivate var isPunctuationOrSymbol: Bool {
    switch self {
    case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation, .finalPunctuation, .otherPunctuation, .mathSymbol,
      .currencySymbol, .modifierSymbol, .otherSymbol:
      true
    default: false
    }
  }
}
