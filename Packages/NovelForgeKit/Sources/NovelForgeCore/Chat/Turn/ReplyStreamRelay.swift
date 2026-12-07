import ShadowAI
import ShadowText

/// One element of the reply's top-level `changeSet`, numbered from 0 among those shown since the last reset.
struct StreamedChange: Equatable, Sendable {
  let index: Int
  let element: ChangeSetElement
}

/// What the relay shows of a reply being written; provisional, since only the settled turn says what the reply held.
enum ReplyStreamEvent: Equatable, Sendable {
  /// Never empty.
  case delta(String)
  case change(StreamedChange)
  /// Everything shown since the last reset is void.
  case reset
}

private let sentenceEnd = builtInPattern(#"[.!?\n]["'”’)\]]*"#, flags: "g")

struct ReplyStreamRelay: Sendable {
  private let refuses: (@Sendable (String) -> Bool)?
  private var scanner = ReplyScanner()
  private var streamed = ""
  private var changes: [String] = []
  private var held = ""
  private var withheld = false

  init(refuses: (@Sendable (String) -> Bool)? = nil) {
    self.refuses = refuses
  }

  init(contentMode: ContentMode, role: String = "chat") {
    guard contentMode == .unrestricted else {
      self.init()
      return
    }
    let scope = outputScope(role: role)
    self.init(refuses: { findHardLine([$0], scope: scope) != nil })
  }

  var replyFound: Bool { scanner.state != .awaitingReply }

  mutating func receive(_ event: StructuredStreamEvent) -> [ReplyStreamEvent] {
    switch event {
    case .attemptStarted, .reset: restart()
    case .textDelta(let chunk): push(chunk)
    case .completed: []
    }
  }

  mutating func push(_ chunk: String) -> [ReplyStreamEvent] {
    var text = ""
    var elements: [ChangeSetElement] = []
    for event in scanner.consume(chunk) {
      switch event {
      case .reply(let decoded): text += decoded
      case .element(let element): elements.append(element)
      }
    }
    var events: [ReplyStreamEvent] = []
    if !text.isEmpty {
      streamed += text
      events += forward(text, final: false)
    }
    for element in visible(elements) {
      events.append(.change(StreamedChange(index: changes.count, element: element)))
      changes.append(Self.canonical(element))
    }
    return events
  }

  mutating func restart() -> [ReplyStreamEvent] {
    scanner = ReplyScanner()
    held = ""
    withheld = false
    guard !streamed.isEmpty || !changes.isEmpty else { return [] }
    streamed = ""
    changes = []
    return [.reset]
  }

  /// Settles against the accepted JSON: a reset is not a full settle, since an answer taken from a later value of the shown attempt emits none.
  mutating func settle(_ result: StructuredResult) -> [ReplyStreamEvent] {
    settle(raw: String(decoding: result.json, as: UTF8.self))
  }

  mutating func settle(raw: String) -> [ReplyStreamEvent] {
    let flushed = forward("", final: true)
    guard !streamed.isEmpty || !changes.isEmpty else { return flushed }
    var final = ReplyScanner()
    var reply = ""
    var elements: [ChangeSetElement] = []
    for event in final.consume(raw) {
      switch event {
      case .reply(let decoded): reply += decoded
      case .element(let element): elements.append(element)
      }
    }
    let settled = visible(elements).map(Self.canonical)
    let same = streamed.jsEquals(reply) && settled.count == changes.count && zip(settled, changes).allSatisfy { $0.jsEquals($1) }
    return same ? flushed : flushed + [.reset]
  }

  private func visible(_ elements: [ChangeSetElement]) -> [ChangeSetElement] {
    guard let refuses else { return elements }
    return elements.filter { element in
      guard let value = try? OrderedJSON(parsing: element.source) else { return false }
      return !refuses(Self.stringLeaves(value).joined(separator: "\n"))
    }
  }

  private mutating func forward(_ text: String, final: Bool) -> [ReplyStreamEvent] {
    guard let refuses else { return text.isEmpty ? [] : [.delta(text)] }
    guard !withheld else { return [] }
    let previous = held.jsLength
    held += text
    let cut = final ? held.jsLength : text.jsMatchAll(sentenceEnd).last.map { previous + $0.endIndex } ?? 0
    guard cut > 0 else { return [] }
    let ready = held.jsSlice(0, cut)
    held = held.jsSlice(cut)
    guard !refuses(ready) else {
      withheld = true
      held = ""
      return []
    }
    return [.delta(ready)]
  }

  private static func canonical(_ element: ChangeSetElement) -> String {
    (try? OrderedJSON(parsing: element.source))?.jsonText ?? element.source
  }

  private static func stringLeaves(_ value: OrderedJSON) -> [String] {
    switch value {
    case .string(let text): [text]
    case .array(let items): items.flatMap(stringLeaves)
    case .object(let object): object.entries.flatMap { stringLeaves($0.value) }
    case .null, .bool, .int, .double: []
    }
  }
}
