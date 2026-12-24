import FolioCore
import Testing

@testable import Folio

@Suite("Section rules", TestTimeLimit.quick)
struct SectionRuleTests {
  private let fields = [FormField(key: "client", label: "Client name"), FormField(key: "plain", label: "")]

  @Test func shouldNameTheQuestionAsTheFormDoes() {
    #expect(SectionRule.sentence(TemplateCondition(key: "client", .equals, "Acme"), fields: fields).contains("Client name"))
    #expect(SectionRule.sentence(TemplateCondition(key: "plain", .isAnswered), fields: fields).contains("plain"))
    #expect(SectionRule.sentence(TemplateCondition(key: "gone", .contains, "x"), fields: fields).contains("gone"))
  }

  @Test func shouldSayEveryComparisonInItsOwnWords() {
    let sentences = ConditionOperator.allCases.map { SectionRule.sentence(TemplateCondition(key: "client", $0, "Acme"), fields: fields) }
    #expect(Set(sentences).count == ConditionOperator.allCases.count)
    #expect(!sentences.contains(SectionRule.sentence(nil, fields: fields)))
  }
}
