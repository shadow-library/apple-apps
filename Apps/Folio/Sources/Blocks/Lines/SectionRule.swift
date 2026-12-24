import FolioCore
import Foundation

nonisolated enum SectionRule {
  static func sentence(_ condition: TemplateCondition?, fields: [FormField]) -> String {
    guard let condition else { return String(localized: "Always kept. Add a condition.", table: "Blocks") }
    let label = fields.first { $0.key == condition.key }?.label ?? ""
    let name = label.isEmpty ? condition.key : label
    return switch condition.comparison {
    case .equals: String(localized: "Kept when “\(name)” is “\(condition.value)”", table: "Blocks")
    case .notEquals: String(localized: "Kept when “\(name)” is not “\(condition.value)”", table: "Blocks")
    case .contains: String(localized: "Kept when “\(name)” contains “\(condition.value)”", table: "Blocks")
    case .isAnswered: String(localized: "Kept when “\(name)” is answered", table: "Blocks")
    case .isNotAnswered: String(localized: "Kept when “\(name)” is not answered", table: "Blocks")
    }
  }
}
