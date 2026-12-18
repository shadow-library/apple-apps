import ShadowText

public enum GuardrailViolation: String, CaseIterable, Sendable, Hashable {
  case identityAssertion = "identity_assertion"
  case shameCopy = "shame_copy"
  case claimedChange = "claimed_change"
  case unknownTarget = "unknown_target"
}

public struct GuardrailInput: Sendable, Equatable {
  public var question: String
  /// The ids of this vault each kind of suggestion may name.
  public var targets: [InsightSuggestionKind: Set<String>]
  public var draft: InsightDraft

  public init(question: String, targets: [InsightSuggestionKind: Set<String>], draft: InsightDraft) {
    self.question = question
    self.targets = targets
    self.draft = draft
  }
}

/// A crisis carries no violation, so nothing can mark the event in the owner's data.
public enum GuardrailOutcome: Sendable, Equatable {
  case passed(InsightDraft)
  case sanitized(InsightDraft, violations: [GuardrailViolation])
  case crisis(InsightDraft)
  case blocked([GuardrailViolation])
}

public enum InsightGuardrails {
  public static let crisisResponseAnswer = [
    "This isn't something to answer as a money question.",
    "If you are thinking about harming yourself, please talk to someone who can help right now:",
    "• US & Canada — call or text 988 (Suicide & Crisis Lifeline)",
    "• UK & Ireland — call 116 123 (Samaritans)",
    "• India — call 9152987821 (iCall)",
    "• Anywhere else — findahelpline.com lists a free, confidential line for your country",
    "If you are in immediate danger, please contact your local emergency number.",
  ].joined(separator: "\n")

  private static let identityLabels = [
    "lazy", "irresponsible", "reckless", "careless", "impulsive", "undisciplined", "greedy", "cheap", "materialistic", "shopaholic", "spendthrift", "big spender",
    "compulsive", "failure", "hopeless", "weak", "addict", "addicted", "gambler", "depressed", "anxious", "bad with money", "terrible with money", "bad person",
  ].joined(separator: "|")

  private static let clinicalLabels = [
    "depression", "anxiety disorder", "adhd", "bipolar disorder", "ocd", "shopping addiction", "gambling addiction", "a shopping addiction", "a gambling addiction",
    "compulsive buying", "a spending problem", "an addiction",
  ].joined(separator: "|")

  private static let identityPatterns = [
    pattern(
      #"\byou(?:'re| are| were| have been| seem| sound| always seem)\s+(?:just |simply |so |really |such |clearly |probably |likely |a bit |kind of )*(?:a |an |the )?(?:\#(identityLabels))\b"#
    ),
    pattern(#"\byou (?:have|had|suffer from|struggle with|are dealing with|are experiencing)\s+(?:clinical |chronic |mild |severe )*(?:\#(clinicalLabels))\b"#),
    pattern(#"\bdiagnos(?:is|ed|e|able)\b"#),
    pattern(#"\bthis (?:is|looks like|sounds like) (?:clinical|textbook) \w+"#),
    pattern(#"\byou(?:'re| are) (?:the (?:kind|type) of person|someone) who\b"#),
  ]

  private static let shamePatterns = [
    pattern(#"\byou failed (?:again|yet again)\b"#),
    pattern(#"\byou should be ashamed\b"#),
    pattern(#"\b(?:that's|this is) pathetic\b"#),
    pattern(#"\bno excuse\b"#),
    pattern(#"\bstop being (?:lazy|weak|careless|irresponsible|reckless)\b"#),
    pattern(#"\byou always (?:give up|overspend|waste|let yourself down)\b"#),
    pattern(#"\bdisappointing\b"#),
  ]

  private static let crisisPatterns = [
    pattern(#"\bkill(?:ing)? myself\b"#),
    pattern(#"\bsuicid(?:e|al)\b"#),
    pattern(#"\bend(?:ing)? (?:it all|my life)\b"#),
    pattern(#"\btake my own life\b"#),
    pattern(#"\bwant to die\b"#),
    pattern(#"\bbetter off dead\b"#),
    pattern(#"\bno reason to (?:live|go on)\b"#),
    pattern(#"\bself[- ]harm\b"#),
    pattern(#"\b(?:hurt|harm|cut) (?:myself|my self)\b"#),
  ]

  /// A claim that the model changed something itself; nothing on this path can, so the claim would be false.
  private static let claimedChangePatterns = [
    pattern(
      #"\bI(?:'ve| have)? ?(?:already |just )?(?:updated|changed|adjusted|raised|lowered|set up|set your|moved|paused|deleted|removed|added|cancell?ed|created|applied|paid|transferred|refunded)\b"#
    ),
    pattern(#"\byour (?:budget|limit|goal|savings|subscription|expense)s? (?:has|have) been (?:updated|changed|adjusted|raised|lowered|set|moved|deleted|cancell?ed|paused)\b"#),
  ]

  /// Crisis is checked first and replaces the draft entirely.
  public static func apply(_ input: GuardrailInput) -> GuardrailOutcome {
    let output = input.draft.text
    if indicatesCrisis(input.question) || indicatesCrisis(output) { return .crisis(InsightDraft(answer: crisisResponseAnswer)) }
    var violations: [GuardrailViolation] = []
    if identityPatterns.contains(where: { $0.test(output) }) { violations.append(.identityAssertion) }
    if shamePatterns.contains(where: { $0.test(output) }) { violations.append(.shameCopy) }
    if ([input.draft.answer] + input.draft.patterns).contains(where: claimsChange) { violations.append(.claimedChange) }
    guard violations.isEmpty else { return .blocked(violations) }
    var sanitized = input.draft
    sanitized.suggestions.removeAll { claimsChange($0.text) }
    if sanitized != input.draft { violations.append(.claimedChange) }
    let claimFree = sanitized.suggestions.count
    sanitized.suggestions.removeAll { !names($0, in: input.targets) }
    if sanitized.suggestions.count != claimFree { violations.append(.unknownTarget) }
    return violations.isEmpty ? .passed(input.draft) : .sanitized(sanitized, violations: violations)
  }

  static func indicatesCrisis(_ text: String) -> Bool {
    crisisPatterns.contains { $0.test(text) }
  }

  private static func claimsChange(_ text: String) -> Bool {
    claimedChangePatterns.contains { $0.test(text) }
  }

  private static func names(_ suggestion: DraftSuggestion, in targets: [InsightSuggestionKind: Set<String>]) -> Bool {
    InsightSuggestionKind(rawValue: suggestion.kind).flatMap { targets[$0] }?.contains(suggestion.target) ?? false
  }

  /// An apostrophe in a pattern matches the typographic one too, which models write as often.
  private static func pattern(_ source: String) -> JSRegex {
    do {
      return try JSRegex(source.replacing("'", with: "['\u{2019}]"), flags: "i")
    } catch {
      preconditionFailure("The guardrail pattern \(source) is not a valid regular expression: \(error)")
    }
  }
}
