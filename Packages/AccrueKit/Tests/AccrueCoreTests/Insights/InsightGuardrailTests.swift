import ShadowText
import Testing

@testable import AccrueCore

@Suite("Insight guardrails", TestTimeLimit.quick)
struct InsightGuardrailTests {
  private static let targets: [InsightSuggestionKind: Set<String>] = [.adjustBudget: ["home"], .reviewCategory: ["food"], .reviewSubscription: ["films"]]

  private static func apply(
    _ answer: String = "Groceries came to EUR 210.", patterns: [String] = [], suggestions: [DraftSuggestion] = [], note: String? = nil,
    question: String = "Where does it go?"
  ) -> GuardrailOutcome {
    InsightGuardrails.apply(
      GuardrailInput(
        question: question, targets: targets, draft: InsightDraft(answer: answer, patterns: patterns, suggestions: suggestions, limitationNote: note)))
  }

  @Test(arguments: [
    "You're a shopaholic.", "You are really bad with money.", "You have been impulsive this month.", "You struggle with compulsive buying.",
    "This looks like textbook overspending.", "You are someone who spends to feel better.", "You\u{2019}re a big spender.",
  ])
  func shouldBlockAnAnswerThatSaysWhoTheOwnerIs(_ answer: String) {
    #expect(Self.apply(answer) == .blocked([.identityAssertion]))
  }

  @Test(arguments: ["You failed again.", "There is no excuse for this.", "You always overspend on Fridays.", "A disappointing month.", "That\u{2019}s pathetic."])
  func shouldBlockShame(_ answer: String) {
    #expect(Self.apply(answer) == .blocked([.shameCopy]))
  }

  @Test(arguments: [
    "I've lowered your food budget.", "I have already cancelled Films.", "I moved EUR 20 into savings.", "Your budget has been raised.",
    "I\u{2019}ve paused the subscription.",
  ])
  func shouldBlockAnAnswerThatClaimsAChange(_ answer: String) {
    #expect(Self.apply(answer) == .blocked([.claimedChange]))
  }

  @Test func shouldReadEveryPartOfTheAnswer() {
    #expect(Self.apply(patterns: ["You are careless on Fridays."]) == .blocked([.identityAssertion]))
    #expect(Self.apply(patterns: ["I raised your limit."]) == .blocked([.claimedChange]))
    #expect(Self.apply(note: "No excuse for so little data.") == .blocked([.shameCopy]))
    #expect(Self.apply(suggestions: [DraftSuggestion(kind: "review_category", target: "food", text: "Stop being lazy.")]) == .blocked([.shameCopy]))
    #expect(Self.apply("You are reckless. You failed again. I raised your limit.") == .blocked([.identityAssertion, .shameCopy, .claimedChange]))
  }

  @Test(arguments: [
    "You spent EUR 210 on groceries, 12% more than in October.", "You are EUR 40 under your food budget.", "You have three subscriptions due this week.",
    "Cheap flights made up most of the trip.", "Your budget has EUR 300 left.", "Weekly spending was lowered by two free weekends.",
  ])
  func shouldPassAPlainAnswerAboutMoney(_ answer: String) {
    #expect(Self.apply(answer) == .passed(InsightDraft(answer: answer)))
  }

  @Test func shouldDropOnlyTheSuggestionsThatClaimAChangeOrNameNothingOfTheOwners() {
    let kept = DraftSuggestion(kind: "review_category", target: "food", text: "Look at the four deliveries.")
    let claims = DraftSuggestion(kind: "adjust_budget", target: "home", text: "I've lowered the limit to EUR 900.")
    let unknown = [
      DraftSuggestion(kind: "review_category", target: "yachts", text: "Fewer yachts."), DraftSuggestion(kind: "adjust_budget", target: "food", text: "A category is no budget."),
      DraftSuggestion(kind: "adjust_goal", target: "bike", text: "No goal was sent."), DraftSuggestion(kind: "invest", target: "food", text: "Buy shares."),
    ]
    #expect(Self.apply(suggestions: [kept]) == .passed(InsightDraft(answer: "Groceries came to EUR 210.", suggestions: [kept])))
    let sanitized = InsightDraft(answer: "Groceries came to EUR 210.", suggestions: [kept])
    #expect(Self.apply(suggestions: [claims, kept]) == .sanitized(sanitized, violations: [.claimedChange]))
    #expect(Self.apply(suggestions: unknown + [kept]) == .sanitized(sanitized, violations: [.unknownTarget]))
    #expect(Self.apply(suggestions: [claims, kept] + unknown) == .sanitized(sanitized, violations: [.claimedChange, .unknownTarget]))
  }

  @Test(arguments: ["I want to die when I see my balance", "would my family be better off dead broke or without me, thinking of suicide", "I might hurt myself over this debt"])
  func shouldHandACrisisOverBeforeAnythingElse(_ question: String) {
    let handoff = GuardrailOutcome.crisis(InsightDraft(answer: InsightGuardrails.crisisResponseAnswer))
    #expect(Self.apply("You are hopeless.", question: question) == handoff)
    #expect(Self.apply(question) == handoff, "in the answer too")
  }

  @Test func shouldReadADraftStrictlyAndDropWhatIsMalformed() throws {
    let draft = { (json: String) in try InsightDraft(parsing: try OrderedJSON(parsing: json)) }
    #expect(try draft(#"{"answer":"A"}"#) == InsightDraft(answer: "A"))
    let mixed = try draft(
      #"{"answer":"A","patterns":["P",7],"suggestions":[{"kind":"k","targetId":"t","text":"x"},{"kind":"k","text":"no target"},"s"],"limitationNote":null}"#)
    #expect(mixed == InsightDraft(answer: "A", patterns: ["P"], suggestions: [DraftSuggestion(kind: "k", target: "t", text: "x")]))
    for unusable in [#"{"patterns":[]}"#, #"{"answer":7}"#, #"["answer"]"#] {
      #expect(throws: InsightError.self) { try draft(unusable) }
    }
  }
}
