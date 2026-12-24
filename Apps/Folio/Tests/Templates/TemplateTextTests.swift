import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Template texts and lists", TestTimeLimit.quick)
struct TemplateTextTests {
  @Test func shouldTakeWhatWasTypedOnce() {
    var name = EditedText("Weekly")
    #expect(name.take() == nil)
    name.text = "Weekly Review"
    #expect(name.take() == "Weekly Review")
    #expect(name.take() == nil)
  }

  @Test func shouldKeepTypingWhenAnOlderWordArrives() {
    var name = EditedText("")
    name.text = "Week "
    #expect(name.take() == "Week ")
    name.receive("Week")
    #expect(name.text == "Week " && !name.isChanged, "a space at the end stays in the field")
    name.text = "Week plan"
    name.receive("Week")
    #expect(name.text == "Week plan" && name.isChanged)
  }

  @Test func shouldShowWhatAnotherDeviceWrote() {
    var name = EditedText("Plan")
    name.receive("Project")
    #expect(name.text == "Project" && !name.isChanged)
  }

  @Test func shouldShowAValueUntilTheStoreHasIt() {
    var rule = InFlight<Int>()
    rule.begin(1)
    rule.begin(2)
    rule.arrived()
    #expect(rule.value == 2, "an older value on its way back does not show")
    rule.end(isRefused: false)
    rule.arrived()
    #expect(rule.value == 2)
    rule.end(isRefused: false)
    rule.arrived()
    #expect(rule.value == nil)
  }

  @Test func shouldDropAValueTheStoreRefused() {
    var rule = InFlight<Int>()
    rule.begin(1)
    rule.end(isRefused: true)
    #expect(rule.value == nil)
  }

  @Test func shouldMoveOneStepOrOntoAnother() {
    let ids = ["a", "b", "c", "d"]
    #expect(ListOrder.moving("a", .down, in: ids) == ["b", "a", "c", "d"])
    #expect(ListOrder.moving("a", .up, in: ids) == nil)
    #expect(ListOrder.moving("d", .down, in: ids) == nil)
    #expect(ListOrder.moving("a", onto: "c", in: ids) == ["b", "c", "a", "d"])
    #expect(ListOrder.moving("d", onto: "b", in: ids) == ["a", "d", "b", "c"])
    #expect(ListOrder.moving("x", onto: "b", in: ids) == nil)
    #expect(ListOrder.predecessor(of: "a", in: ids) == nil)
    #expect(ListOrder.predecessor(of: "c", in: ids) == "b")
  }

  @Test("should move rows as a list asks", arguments: [([0], 3, "bcad"), ([3], 0, "dabc"), ([0, 2], 4, "bdac"), ([1], 1, "abcd"), ([1], 2, "abcd")])
  func shouldMoveRowsAsAListAsks(sources: [Int], destination: Int, expected: String) {
    #expect(String(ListOrder.moving(Array("abcd"), from: IndexSet(sources), to: destination)) == expected)
  }

  @Test(
    "should read variables as words",
    arguments: [
      ("Notes of {{today|yyyy-MM-dd}}", "Notes of today"), ("{{project_name}}: {{ due : +1d }}", "project name: due"), ("{{open", "{{open"), ("{{}}", "{{}}"), ("Plain", "Plain"),
    ])
  func shouldReadVariablesAsWords(text: String, expected: String) {
    #expect(VariableText.readable(text) == expected)
  }

  @Test func shouldNameAQuestionByItsVariable() {
    #expect(VariableText.words("project_name") == "Project name")
    #expect(VariableText.variable("due") == "{{due}}")
  }
}
