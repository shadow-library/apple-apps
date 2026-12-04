import Foundation
import Testing

@_spi(Testing) @testable import ShadowText

@Suite("JSRegex work bound", TestTimeLimit.standard)
struct JSRegexWorkBoundTests {
  static let sentenceBreak = #"(?<=[.!?]["'”’)\]]*)\s+|(?<=[。！？][」』"'”’)]*)(?![」』"'”’)])|\n+"#

  @Test func shouldGiveUpOnQuadraticLookbehindInputWithinSeconds() throws {
    let text = String(repeating: ")", count: 100_000)
    let separator = try JSRegex(Self.sentenceBreak)
    let clock = ContinuousClock()
    var pieces: [String] = []
    let elapsed = clock.measure { pieces = text.jsSplit(separator) }
    #expect(pieces == [text])
    #expect(elapsed < .seconds(10))
  }

  @Test func shouldGiveUpOnExponentialBacktracking() throws {
    let regex = try JSRegex("^(a|aa)+$")
    let units = (String(repeating: "a", count: 80) + "b").jsCodeUnits
    var machine = regex.machine(for: units)
    let clock = ContinuousClock()
    var found: [Int]?
    let elapsed = clock.measure { found = machine.search(from: 0) }
    #expect(found == nil)
    #expect(machine.isExhausted)
    #expect(elapsed < .seconds(10))
  }

  @Test func shouldTreatAnExhaustedMachineAsHavingNoMatchAnywhere() throws {
    let regex = try JSRegex("^(a|aa)+$")
    var machine = regex.machine(for: (String(repeating: "a", count: 80) + "b").jsCodeUnits)
    _ = machine.search(from: 0)
    #expect(machine.match(at: 0) == nil)
    #expect(machine.allMatches().isEmpty)
    #expect(!regex.test(String(repeating: "a", count: 80) + "b"))
    #expect(String(repeating: "a", count: 80).jsReplace(regex, "x") == "x")
  }

  @Test func shouldNotLetAnExhaustedLookaheadPassAsANegativeOne() throws {
    let regex = try JSRegex("(?!^(a|aa)+$)a")
    var machine = regex.machine(for: (String(repeating: "a", count: 80) + "b").jsCodeUnits)
    #expect(machine.search(from: 0) == nil)
    #expect(machine.isExhausted)
  }

  @Test func shouldLeaveLegitimateLargeInputsUnbounded() throws {
    let prose = String(repeating: "The tide came in. \"Where is she?\" he asked (quietly). ", count: 4_000)
    let separator = try JSRegex(Self.sentenceBreak)
    var machine = separator.machine(for: prose.jsCodeUnits)
    #expect(!machine.allMatches().isEmpty)
    #expect(!machine.isExhausted)
    let word = try JSRegex(#"[\p{L}\p{N}]+(?:'[\p{L}]+)?"#, flags: "gu")
    #expect(prose.jsMatchAll(word).count == 4_000 * 10)
  }

  @Test func shouldKeepTheFullSplitOfShortInput() throws {
    let separator = try JSRegex(Self.sentenceBreak)
    #expect("One. Two! Three?".jsSplit(separator) == ["One.", "Two!", "Three?"])
  }

  @Test func shouldReportExhaustionToACallerThatChecks() throws {
    let text = String(repeating: "a", count: 80) + "b"
    let regex = try JSRegex("^(a|aa)+$")
    #expect(regex.test(text, whenExhausted: true))
    #expect(!regex.test(text, whenExhausted: false))
    #expect(throws: JSRegexExhausted.self) { try regex.execChecked(text) }
    #expect(try regex.execChecked("aaa")?.text == "aaa")
    #expect(try regex.execChecked("aab") == nil)
    #expect(try JSRegex("a").limitingWork(to: -1_000).test("a", whenExhausted: true))
    #expect(throws: JSRegexExhausted.self) { try JSRegex("b").limitingWork(to: -1_000).execChecked("b") }
  }
}
