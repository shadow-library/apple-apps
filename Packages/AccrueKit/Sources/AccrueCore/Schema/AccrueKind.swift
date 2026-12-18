import ShadowStore

public enum AccrueKind: String, CaseIterable, Sendable {
  case accountSettings = "ac_account_settings"
  case expense = "ac_expense"
  case expenseChange = "ac_expense_change"
  case expenseCategory = "ac_expense_category"
  case expensePreset = "ac_expense_preset"
  case receipt = "ac_receipt"
  case fxRate = "ac_fx_rate"
  case subscription = "ac_subscription"
  case budget = "ac_budget"
  case periodClose = "ac_period_close"
  case savingsGoal = "ac_savings_goal"
  case insightSchedule = "ac_insight_schedule"
  case insight = "ac_insight"

  public var entityKind: EntityKind {
    guard let kind = EntityKind(rawValue) else { preconditionFailure("\(rawValue) is a valid entity kind") }
    return kind
  }

  public init?(_ kind: EntityKind) {
    guard let match = Self.allCases.first(where: { $0.rawValue.utf8.elementsEqual(kind.rawValue.utf8) }) else { return nil }
    self = match
  }
}
