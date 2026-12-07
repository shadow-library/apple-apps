import ShadowCore
import ShadowText

private let toolLimit = 64
private let maxSources = 64

/// One lookup as a reply's trace names it: never the result.
struct TurnTraceSource: Equatable, Sendable {
  let tool: String
  let args: ChatTraceArgs
  let status: ChatTraceStatus

  fileprivate var key: String {
    "\(tool)\u{0}\(args.entries.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\u{0}"))"
  }

  var json: JSONValue {
    var args = [String: JSONValue]()
    for entry in self.args.entries {
      switch entry.value {
      case .text(let text): args[entry.key] = .string(text)
      case .count(let number): if let whole = Int64(exactly: number) { args[entry.key] = .int(whole) }
      }
    }
    return .object(["tool": .string(tool), "args": .object(args), "status": .string(status.rawValue)])
  }

  init(tool: String, args: ChatTraceArgs, status: ChatTraceStatus) {
    self.tool = tool
    self.args = args
    self.status = status
  }

  init?(json: JSONValue) {
    guard let fields = json.objectValue, let tool = fields["tool"]?.stringValue, let args = fields["args"]?.objectValue,
      let status = fields["status"]?.stringValue.flatMap(ChatTraceStatus.init(rawValue:))
    else { return nil }
    let entries = args.keys.sorted().compactMap { key -> ChatTraceArgs.Entry? in
      switch args[key] {
      case .string(let text)?: ChatTraceArgs.Entry(key: key, value: .text(text))
      case .int(let number)?: ChatTraceArgs.Entry(key: key, value: .count(Double(number)))
      default: nil
      }
    }
    self.init(tool: tool, args: ChatTraceArgs(entries: entries), status: status)
  }
}

struct TurnTraceCollector: Sendable {
  private var sources: [TurnTraceSource] = []
  private let startedAt: Double
  private var running = 0
  private var waitingSince: Double?
  private var writingSince: Double?
  private var thoughtMs = 0.0
  private var replyAt: Double?
  private var changeAt: Double?
  private var written = false
  private var supersede = false

  init(at now: Double, carrying sources: [TurnTraceSource] = []) {
    startedAt = now
    waitingSince = now
    self.sources = Array(sources.prefix(maxSources))
  }

  var recorded: [TurnTraceSource] { sources }

  mutating func observe(_ event: ReplyStreamEvent, at now: Double) {
    switch event {
    case .delta: wrote(reply: true, at: now)
    case .change: wrote(reply: false, at: now)
    case .reset: reset(at: now)
    }
  }

  mutating func lookupStarted(at now: Double) {
    running += 1
    paused(at: now)
  }

  mutating func lookupSettled(tool: String, args: ChatTraceArgs, status: ChatTraceStatus, at now: Double) {
    running = max(0, running - 1)
    paused(at: now)
    let clippedTool = tool.jsLength > toolLimit ? "\(tool.jsSlice(0, toolLimit).jsTrimEnd())…" : tool
    let source = TurnTraceSource(tool: clippedTool, args: args, status: status)
    if let index = sources.firstIndex(where: { $0.key.jsEquals(source.key) }) {
      sources[index] = source
      return
    }
    guard sources.count < maxSources else { return }
    sources.append(source)
  }

  mutating func supersedeOnNextWrite() {
    supersede = written
  }

  func finish(at end: Double) -> JSONValue {
    let thinkMs = thoughtMs + (waitingSince.map { max(0, end - $0) } ?? 0)
    let firstWrite = [replyAt, changeAt].compactMap { $0 }.min() ?? end
    var timing: [String: JSONValue] = [
      "readMs": Self.elapsed(firstWrite - startedAt - thinkMs), "thinkMs": Self.elapsed(thinkMs), "workedMs": Self.elapsed(end - startedAt),
    ]
    if let replyAt { timing["writeMs"] = Self.elapsed((changeAt ?? end) - replyAt) }
    if let changeAt { timing["saveMs"] = Self.elapsed(end - changeAt) }
    return .object(["sources": .array(sources.map(\.json)), "timing": .object(timing)])
  }

  private static func elapsed(_ milliseconds: Double) -> JSONValue {
    .int(Int64(exactly: max(0, milliseconds).rounded()) ?? 0)
  }

  private mutating func paused(at now: Double) {
    writingSince = nil
    waitingSince = running > 0 ? nil : (waitingSince ?? now)
  }

  private mutating func wrote(reply: Bool, at now: Double) {
    if supersede { reset(at: now) }
    written = true
    if reply {
      replyAt = replyAt ?? now
    } else {
      changeAt = changeAt ?? now
    }
    guard writingSince == nil else { return }
    if let waitingSince { thoughtMs += max(0, now - waitingSince) }
    waitingSince = nil
    writingSince = now
  }

  private mutating func reset(at now: Double) {
    supersede = false
    guard written else { return }
    written = false
    paused(at: now)
    replyAt = nil
    changeAt = nil
  }
}
