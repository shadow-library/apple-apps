import Foundation
import Testing

@testable import FolioCore

@Suite("TemplateForm", TestTimeLimit.quick)
struct TemplateFormTests {
  @Test func shouldRefuseAnswersThatDoNotFitTheirQuestion() {
    let form = [
      FormField(key: "name", label: "Name", required: true), FormField(key: "age", label: "Age", type: .number), FormField(key: "day", label: "Day", type: .date),
      FormField(key: "size", label: "Size", type: .choice, required: true, choices: ["Small", "Large"]), FormField(key: "gift", label: "Gift", type: .toggle, required: true),
    ]
    func reasons(_ answers: FormAnswers) -> [String: FolioError.Code] {
      Dictionary(TemplateForm.problems(with: answers, for: form, in: .sample).map { ($0.key, $0.reason) }) { $1 }
    }
    #expect(reasons([:]) == ["name": .answerRequired, "size": .answerRequired])
    #expect(reasons(["name": .text("  "), "size": .text("Small")]) == ["name": .answerRequired])
    #expect(
      reasons(["name": .text("A"), "size": .text("Medium"), "age": .text("ten"), "day": .text("soon")]) == [
        "size": .answerNotChoice, "age": .answerNotNumber, "day": .answerNotDate,
      ])
    #expect(reasons(["NAME": .text("A"), "size": .text("Large"), "age": .text(" 1.5 "), "day": .text("2026-03-09"), "gift": .text("maybe")]) == ["gift": .answerNotChoice])
    #expect(reasons(["name": .number(3), "size": .text("Large"), "age": .number(3), "day": .date(DateValue(.on("2026-03-09"))), "gift": .flag(false)]).isEmpty)
  }

  @Test func shouldReadANumberInTheOwnersLanguage() throws {
    var context = TemplateContext.sample
    context.language.decimalSeparator = ","
    let form = [FormField(key: "price", label: "Price", type: .number)]
    #expect(TemplateForm.resolve(form, ["price": .text("1,5")], in: context).answers["price"] == .number(try #require(Decimal(string: "1.5"))))
    #expect(TemplateForm.problems(with: ["price": .text("1,5")], for: form, in: .sample).map(\.reason) == [.answerNotNumber])
  }

  @Test(arguments: [("1.500", "1500"), ("-12.500.000", "-12500000"), ("1.500,25", "1500.25"), ("1.5", "1.5"), ("0.125", "0.125"), ("1500,5", "1500.5")])
  func shouldReadPointsAsGroupsWhereACommaIsTheDecimalSeparator(_ typed: String, _ expected: String) throws {
    var context = TemplateContext.sample
    context.language.decimalSeparator = ","
    let form = [FormField(key: "price", label: "Price", type: .number)]
    #expect(TemplateForm.resolve(form, ["price": .text(typed)], in: context).answers["price"] == .number(try #require(Decimal(string: expected))))
  }

  @Test func shouldReadAPointAsTheDecimalSeparatorItIs() throws {
    let form = [FormField(key: "price", label: "Price", type: .number)]
    #expect(TemplateForm.resolve(form, ["price": .text("1.500")], in: .sample).answers["price"] == .number(try #require(Decimal(string: "1.5"))))
  }

  @Test func shouldFillInDefaults() {
    let form = [
      FormField(key: "day", label: "Day", type: .date, defaultText: "{{today:+1d}}"),
      FormField(key: "size", label: "Size", type: .choice, choices: ["Small", "Large"], defaultText: "Large"),
      FormField(key: "gift", label: "Gift", type: .toggle, defaultText: "true"), FormField(key: "note", label: "Note", defaultText: "For {{day|EEEE}} in {{parent}}"),
      FormField(key: "seats", label: "Seats", type: .number, defaultText: "4"), FormField(key: "plain", label: "Plain"),
    ]
    let expected: FormAnswers = [
      "day": .date(DateValue(.on("2026-03-10"))), "size": .text("Large"), "gift": .flag(true), "note": .text("For Tuesday in Projects"), "seats": .number(4),
    ]
    #expect(TemplateForm.defaults(of: form, in: .sample) == expected)
    let answered = TemplateForm.resolve(form, ["day": .text("2026-03-14"), "note": .text(""), "seats": .text("")], in: .sample).answers
    #expect(answered["day"] == .date(DateValue(.on("2026-03-14"))))
    #expect(answered["note"] == nil && answered["seats"] == nil, "an answer that was cleared stays empty")
  }

  @Test func shouldFillDefaultsFromTheAnswersGivenSoFar() {
    let form = [
      FormField(key: "project", label: "Project"), FormField(key: "file", label: "File", defaultText: "{{project|lower}}.txt"),
      FormField(key: "seats", label: "Seats", type: .number),
    ]
    #expect(TemplateForm.completed([:], for: form, in: .sample)["file"] == .text(".txt"))
    let answers = TemplateForm.completed(["project": .text("Roof"), "seats": .text("many")], for: form, in: .sample)
    #expect(answers["file"] == .text("roof.txt"))
    #expect(answers["seats"] == .text("many"), "an answer that does not fit is kept as it was typed")
  }

  @Test func shouldRefuseQuestionsThatCannotWork() {
    let form = [
      FormField(key: "name", label: "Name"), FormField(key: "Name", label: "Again"), FormField(key: "", label: "None"), FormField(key: "two words", label: "Two"),
      FormField(key: "today", label: "Today"), FormField(key: "title", label: "Title"), FormField(key: "größe", label: "Größe"),
      FormField(key: "size", label: "Size", type: .choice, choices: [" "]), FormField(key: "color", label: "Color", type: .choice, choices: ["Red", "Red"]),
      FormField(key: String(repeating: "a", count: 41), label: "Long"),
    ]
    let problems = TemplateForm.problems(in: form)
    #expect(problems.map(\.index) == [1, 2, 3, 4, 7, 8, 9])
    #expect(
      problems.map(\.reason) == [.formKeyTaken, .formKeyInvalid, .formKeyInvalid, .formKeyReserved, .formChoicesMissing, .formChoiceTaken, .formKeyInvalid])
  }

  @Test(arguments: [
    ("Client name", "client_name"), ("  Who's there? ", "who_s_there"), ("Größe", "große"), ("Café №1", "cafe_1"), ("会議名", "会議名"), ("???", "question"), ("Date", "date_2"),
    ("Name", "name_3"), ("Title", "title"),
  ])
  func shouldSuggestAKeyNobodyHas(_ label: String, _ expected: String) {
    let key = FormKey.suggested(for: label, besides: ["name", "Name_2"])
    #expect(key == expected)
    #expect(FormKey.isWellFormed(key))
  }

  @Test func shouldSuggestAKeyForALongLabel() {
    let key = FormKey.suggested(for: String(repeating: "word ", count: 40))
    #expect(FormKey.isWellFormed(key))
    #expect(FormKey.isWellFormed(FormKey.suggested(for: String(repeating: "word ", count: 40), besides: [key])))
  }

  @Test func shouldSuggestEveryQuestionAKeyOfItsOwn() {
    var keys = [String]()
    for _ in 0..<50 { keys.append(FormKey.suggested(for: "Item", besides: keys)) }
    #expect(Set(keys).count == 50)
  }
}
