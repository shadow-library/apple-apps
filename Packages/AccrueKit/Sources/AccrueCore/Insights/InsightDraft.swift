import ShadowText

public struct DraftSuggestion: Sendable, Equatable {
  public let kind: String
  public let target: String
  public let text: String

  public init(kind: String, target: String, text: String) {
    self.kind = kind
    self.target = target
    self.text = text
  }

  init?(_ raw: OrderedJSON) {
    guard case .object(let object) = raw, let kind = object["kind"]?.stringValue, let target = object["targetId"]?.stringValue, let text = object["text"]?.stringValue
    else { return nil }
    self.init(kind: kind, target: target, text: text)
  }
}

/// The model's answer before the guardrails have seen it.
public struct InsightDraft: Sendable, Equatable {
  public var answer: String
  public var patterns: [String]
  public var suggestions: [DraftSuggestion]
  public var limitationNote: String?

  public init(answer: String, patterns: [String] = [], suggestions: [DraftSuggestion] = [], limitationNote: String? = nil) {
    self.answer = answer
    self.patterns = patterns
    self.suggestions = suggestions
    self.limitationNote = limitationNote
  }

  public init(parsing raw: OrderedJSON) throws(InsightError) {
    guard case .object(let draft) = raw, let answer = draft["answer"]?.stringValue else { throw .unusableAnswer }
    self.init(
      answer: answer, patterns: draft["patterns"]?.arrayValue?.compactMap(\.stringValue) ?? [],
      suggestions: draft["suggestions"]?.arrayValue?.compactMap(DraftSuggestion.init) ?? [], limitationNote: draft["limitationNote"]?.stringValue)
  }

  var text: String {
    ([answer] + patterns + suggestions.map(\.text) + [limitationNote ?? ""]).joined(separator: "\n")
  }
}
