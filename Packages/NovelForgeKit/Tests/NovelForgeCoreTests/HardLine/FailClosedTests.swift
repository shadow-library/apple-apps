@_spi(Testing) import ShadowText
import Testing

@testable import NovelForgeCore

@Suite("Safety checks fail closed when the regex work bound runs out", TestTimeLimit.quick)
struct FailClosedTests {
  private static let exhausted = try! JSRegex("a").limitingWork(to: -10_000)
  private static let ordinary = try! JSRegex("zzz")

  @Test func shouldWithholdTheWholeTextWhenAWithholdingPatternRanOutOfWork() {
    let outcome = applyWithholdings([Withholding(pattern: Self.exhausted, weight: 1, copyFieldsOnly: false)], to: "The heir is Mara.")
    #expect(outcome.text == withheldMarker)
    #expect(outcome.hidden.allSatisfy { $0 })
    #expect(outcome.exhaustedWholeText)
  }

  @Test func shouldWithholdTheWholeTextWhenAReachBodyRanOutOfWork() throws {
    var first = Withholding(pattern: Self.ordinary, weight: 1, copyFieldsOnly: false)
    first.reach = .body(Self.exhausted, rewritesMarkers: false)
    let second = Withholding(pattern: try JSRegex("Mara"), weight: 1, copyFieldsOnly: false)
    let outcome = applyWithholdings([first, second], to: "The heir is Mara.")
    #expect(outcome.text == withheldMarker)
    #expect(outcome.exhaustedWholeText)
  }

  @Test func shouldRefuseAStandaloneTermPatternThatRanOutOfWork() {
    let lexicon = HardLineLexicon(standalone: [Self.exhausted], minor: [], sexual: [], explicit: [])
    #expect(findHardLine(["a quiet harbour"], lexicon: lexicon) == .standaloneTerm)
  }

  @Test func shouldRefuseAMinorPairingWhenEitherSideRanOutOfWork() {
    let minorExhausted = HardLineLexicon(standalone: [], minor: [Self.exhausted], sexual: [Self.exhausted], explicit: [Self.exhausted])
    #expect(findHardLine(["a quiet harbour"], lexicon: minorExhausted) == .minorWithSexualContent)
    #expect(findHardLine(["a quiet harbour"], scope: .background, lexicon: minorExhausted) == .minorWithExplicitAct)
  }

  @Test func shouldStillPassTextThatNoPatternFlags() {
    let lexicon = HardLineLexicon(standalone: [Self.ordinary], minor: [Self.ordinary], sexual: [Self.ordinary], explicit: [Self.ordinary])
    #expect(findHardLine(["a quiet harbour"], lexicon: lexicon) == nil)
  }

  @Test func shouldReportALeakWhenTheTermPatternRanOutOfWork() throws {
    let fact = DisclosureFact(factKey: "heir", text: "the heir lives", terms: ["lost heir"])
    let issues = try scanKnowledgeLeaks("A quiet harbour at dawn.", hidden: [fact]) { _ in Self.exhausted }
    #expect(issues.map(\.factKey) == ["heir"])
    #expect(issues.first?.term == "lost heir")
  }

  @Test func shouldReportNoLeakWhenTheTermPatternFinishedWithoutAMatch() throws {
    let fact = DisclosureFact(factKey: "heir", text: "the heir lives", terms: ["lost heir"])
    #expect(try scanKnowledgeLeaks("A quiet harbour at dawn.", hidden: [fact]).isEmpty)
  }
}
