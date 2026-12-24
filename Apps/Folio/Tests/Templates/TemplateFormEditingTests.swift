import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Template questions and answers", TestTimeLimit.quick)
struct TemplateFormEditingTests {
  private static let context = TemplateBench.context()

  @Test func shouldNameTheVariableAfterTheLabelUntilItIsNamed() {
    var draft = QuestionDraft(besides: [FormField(key: "guest", label: "Guest")])
    draft.label = "Guest"
    #expect(draft.key != "guest" && !draft.key.isEmpty, "a name another question has is not taken")
    draft.label = "Due Day"
    #expect(draft.key == FormKey.suggested(for: "Due Day"))
    draft.rename("due")
    draft.label = "Due on"
    #expect(draft.key == "due")
    draft.label = " "
    #expect(!draft.canSave)
  }

  @Test func shouldAnswerANameTheContentUses() {
    let draft = QuestionDraft(answering: "project_name", besides: [])
    #expect(draft.label == "Project name" && draft.key == "project_name" && draft.canSave)
  }

  @Test func shouldKeepTheNameOfAQuestionThatIsReworded() {
    var draft = QuestionDraft(FormField(key: "who", label: "Who?"))
    draft.label = "Who comes?"
    #expect(draft.key == "who" && !draft.isRenamed)
    draft.rename("guest")
    #expect(draft.isRenamed)
  }

  @Test func shouldSayWhatIsWrongWithAQuestion() {
    let earlier = [FormField(key: "day", label: "Day", type: .date)]
    var draft = QuestionDraft(besides: earlier)
    #expect(draft.problems(after: earlier, in: Self.context).isEmpty, "an empty one is only not ready")
    draft.label = "Size"
    draft.type = .choice
    #expect(draft.problems(after: earlier, in: Self.context) == [.formChoicesMissing])
    draft.choices = [.init("Small"), .init("Large")]
    draft.defaultText = "Large"
    #expect(draft.problems(after: earlier, in: Self.context).isEmpty)
    draft.rename("Day")
    #expect(draft.problems(after: earlier, in: Self.context) == [.formKeyTaken])
    draft.rename("two words")
    #expect(draft.problems(after: earlier, in: Self.context).contains(.formKeyInvalid))
  }

  @Test func shouldCheckADefaultWithVariables() {
    let earlier = [FormField(key: "day", label: "Day", type: .date)]
    var draft = QuestionDraft(besides: earlier)
    draft.label = "Due"
    draft.type = .date
    draft.defaultText = "{{day:+1w}}"
    #expect(draft.problems(after: earlier, in: Self.context).isEmpty)
    draft.defaultText = "soon"
    #expect(draft.problems(after: earlier, in: Self.context) == [.answerNotDate])
  }

  @Test func shouldDropADefaultThatTheNewTypeCannotHave() {
    var draft = QuestionDraft(FormField(key: "a", label: "A", defaultText: "Many"))
    draft.type = .number
    #expect(draft.defaultText.isEmpty)
    draft.defaultText = "{{week}}"
    draft.type = .date
    #expect(draft.defaultText == "{{week}}")
    draft.type = .toggle
    #expect(draft.defaultText.isEmpty && !draft.field.isRequired)
  }

  @Test func shouldAddAndRemoveChoices() {
    var draft = QuestionDraft(FormField(key: "size", label: "Size", type: .choice, choices: ["Small", "Large"], defaultText: "Small"))
    let added = draft.addChoice(after: draft.choices[0].id)
    #expect(draft.choices[1].id == added)
    draft.choices[1].text = "Medium"
    draft.removeChoice(draft.choices[0].id)
    #expect(draft.field.choices == ["Medium", "Large"] && draft.defaultText.isEmpty)
  }

  @Test func shouldPutAQuestionInItsPlace() {
    let form = [FormField(key: "a", label: "A"), FormField(key: "b", label: "B")]
    #expect(form.setting(FormField(key: "c", label: "C"), over: "a").map(\.key) == ["c", "b"])
    #expect(form.setting(FormField(key: "c", label: "C"), over: nil).map(\.key) == ["a", "b", "c"])
    #expect(form.ordered(by: ["b", "a"]).map(\.key) == ["b", "a"])
  }

  @Test func shouldAnswerOnlyWhatHasNoDefault() {
    let form = [
      FormField(key: "title", label: "Title"), FormField(key: "guest", label: "Guest"), FormField(key: "day", label: "Day", type: .date, defaultText: "{{today}}"),
      FormField(key: "size", label: "Size", type: .choice, choices: ["Small"]), FormField(key: "count", label: "Count", type: .number),
    ]
    let answers = SampleAnswers.make(for: form, named: "Plan", in: Self.context)
    #expect(answers == ["title": .text("Plan"), "guest": .text("Guest"), "size": .text("Small"), "count": .number(3)])
  }

  @Test func shouldKeepWhatWasTriedOutUntilTheQuestionChanges() {
    let form = [FormField(key: "guest", label: "Guest"), FormField(key: "count", label: "Count", type: .number)]
    let tried: FormAnswers = ["guest": .text("Ada"), "count": .text("Ada"), "gone": .flag(true)]
    #expect(SampleAnswers.refreshing(tried, for: form, named: "", in: Self.context) == ["guest": .text("Ada"), "count": .number(3)])
    #expect(SampleAnswers.refreshing([:], for: form, named: "", in: Self.context) == ["guest": .text("Guest"), "count": .number(3)])
  }

  @Test func shouldPointAtAMissingAnswerOnlyAfterTheFirstTry() {
    let field = FormField(key: "guest", label: "Guest", required: true)
    let number = FormField(key: "count", label: "Count", type: .number)
    var draft = AnswerDraft(["count": .text("many")])
    let problems = TemplateForm.problems(with: draft.given, for: [field, number], in: Self.context)
    #expect(draft.problem(with: field, among: problems) == nil)
    #expect(draft.problem(with: number, among: problems) == .answerNotNumber)
    draft.showsMissing = true
    #expect(draft.problem(with: field, among: problems) == .answerRequired)
  }

  @Test func shouldShowANumberAsItIsTyped() {
    let field = FormField(key: "count", label: "Count", type: .number, defaultText: "2")
    var draft = AnswerDraft()
    let completed = TemplateForm.completed(draft.given, for: [field], in: Self.context)
    #expect(draft.text(of: field, completed) == "2")
    draft.given["count"] = .text("12.")
    #expect(draft.text(of: field, TemplateForm.completed(draft.given, for: [field], in: Self.context)) == "12.")
    draft.given["count"] = .text("")
    #expect(draft.text(of: field, TemplateForm.completed(draft.given, for: [field], in: Self.context)).isEmpty, "a cleared answer does not go back to the default")
  }
}

@Suite("Template conditions", TestTimeLimit.quick)
struct TemplateConditionTests {
  private static let day = TemplateBench.monday
  private static let fields = [
    FormField(key: "size", label: "Size", type: .choice, choices: ["Small", "Large"]), FormField(key: "remote", label: "Remote", type: .toggle),
    FormField(key: "guest", label: "Guest"),
  ]

  @Test func shouldKnowWhatAConditionIsAbout() {
    #expect(ConditionSubject(key: "SIZE", fields: Self.fields) == .question(Self.fields[0]))
    #expect(ConditionSubject(key: "weekday", fields: Self.fields) == .weekday)
    #expect(ConditionSubject(key: "gone", fields: Self.fields) == .other("gone"))
    let own = [FormField(key: "weekday", label: "Which day")]
    #expect(ConditionSubject(key: "weekday", fields: own) == .question(own[0]), "a question wins over a built-in name")
  }

  @Test func shouldOfferOnlyTestsThatFitAndStartWithOne() {
    for subject in [.weekday, .title, .parent, .other("gone")] + Self.fields.map(ConditionSubject.question) {
      let start = subject.start(weekday: "Monday")
      #expect(subject.tests.contains(ConditionTest(start, about: subject)), "\(subject)")
      #expect(start.key == subject.key)
    }
    #expect(ConditionSubject.question(Self.fields[0]).start(weekday: "Monday").value == "Small")
  }

  @Test("should read a stored condition as the test it was made with", arguments: ConditionTest.allCases)
  func shouldReadBackEachTest(test: ConditionTest) {
    let subject: ConditionSubject = test == .isOn || test == .isOff ? .question(Self.fields[1]) : .question(Self.fields[2])
    #expect(ConditionTest(test.condition(on: subject.key, value: "x"), about: subject) == test)
  }

  @Test func shouldNotTakeATestWithNothingToCompareWith() {
    #expect(ConditionWords.isUnfinished(TemplateCondition(key: "guest", .contains, " "), fields: Self.fields))
    #expect(ConditionWords.isUnfinished(TemplateCondition(key: "guest", .equals, "Ada"), fields: Self.fields) == false)
    #expect(ConditionWords.isUnfinished(TemplateCondition(key: "guest", .isNotAnswered), fields: Self.fields) == false)
    #expect(ConditionWords.isUnfinished(TemplateCondition(key: "remote", .equals), fields: Self.fields) == false, "a toggle is off without a value")
  }

  @Test func shouldNameAStoredDayInTheOwnersLanguage() {
    #expect(ConditionWords.weekday(of: "tuesday") == 1)
    #expect(ConditionWords.weekday(of: "Dienstag") == nil)
    #expect(ConditionWords.value("Tuesday", of: .weekday, today: Self.day) == TemplateLanguage.device.weekdays[1])
    #expect(ConditionWords.value("whenever", of: .weekday, today: Self.day) == "whenever")
  }

  @Test func shouldReadEveryWayAToggleCanBeAskedFor() {
    let remote = ConditionSubject.question(Self.fields[1])
    #expect(ConditionTest(TemplateCondition(key: "remote", .isAnswered), about: remote) == .isOn)
    #expect(ConditionTest(TemplateCondition(key: "remote", .notEquals, "yes"), about: remote) == .isOff)
    #expect(ConditionTest(TemplateCondition(key: "remote", .equals, "no"), about: remote) == .isOff)
  }

  @Test func shouldStoreNumbersTheSameForEveryDevice() {
    #expect(ConditionNumber.stored("2,5", separator: ",") == "2.5")
    #expect(ConditionNumber.shown("2.5", separator: ",") == "2,5")
    #expect(ConditionNumber.stored("2.", separator: ".") == "2.")
  }

  @Test func shouldKeepASectionOnTheDayItNamesInAnyLanguage() async throws {
    var french = TemplateLanguage.english
    french.weekdays = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    let condition = ConditionSubject.weekday.start(weekday: TemplateLanguage.english.weekdays[Self.day.isoWeekday - 1])
    let workspace = try TemplateBench.workspace()
    let template = try await TemplateWrites(workspace).create(.page, named: "Plan")
    _ = try await TemplateBlocks(workspace).addSection(condition, to: template.root)
    let content = try await workspace.read { reads in try TemplateContent.load(template.id, in: reads) }
    func blocks(on day: CivilDate) throws -> Int {
      try #require(RenderedTemplate(content, answers: [:], in: TemplateBench.context(on: day, language: french))).blocks.ordered.count
    }
    #expect(try blocks(on: Self.day) == blocks(on: Self.day.adding(days: 1)) + 1)
  }

  @Test func shouldSayAConditionAsASentence() {
    let sentence = ConditionWords.sentence(TemplateCondition(key: "size", .equals, "Large"), fields: Self.fields, today: Self.day)
    #expect(sentence.contains("Size") && sentence.contains("Large"))
    #expect(ConditionWords.sentence(nil, fields: Self.fields, today: Self.day).isEmpty == false)
  }
}
