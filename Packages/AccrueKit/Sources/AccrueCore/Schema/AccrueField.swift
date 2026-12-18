public protocol AccrueField: RawRepresentable, CaseIterable, Hashable, Sendable where RawValue == String {}

enum CommonField: String {
  case naturalKey = "natural_key"
  case removed
}

public enum ExpenseField: String, AccrueField {
  case amountMinor = "amount_minor"
  case currency
  case occurredOn = "occurred_on"
  case category
  case merchant
  case note
  case receipt
  case rate
  case loggedAtMillis = "logged_at_millis"
  case manualRate = "manual_rate"
  case budget
  case fromSavingsMinor = "from_savings_minor"
  case goal
  case cycle
  case loggedZone = "logged_zone"
}

public enum ExpenseCycleMember: String, AccrueField {
  case subscription
  case amountMinor = "amount_minor"
  case occurredOn = "occurred_on"
  case category
}

public enum ExpenseRateMember: String, AccrueField {
  case rate
  case date
  case quote
}

public enum ManualRateMember: String, AccrueField {
  case rate
  case quote
}

public enum ExpenseChangeMember: String, AccrueField {
  case expense
  case atMillis = "at_millis"
  case changes
  case reason
}

public enum ExpenseFieldChangeMember: String, AccrueField {
  case field
  case from
  case to
}

public enum SubscriptionField: String, AccrueField {
  case name
  case note
  case amountMinor = "amount_minor"
  case currency
  case frequency
  case customIntervalDays = "custom_interval_days"
  case billingDay = "billing_day"
  case anchorOn = "anchor_on"
  case category
  case reminderEnabled = "reminder_enabled"
  case reminderLead = "reminder_lead"
  case active
  case budget
}

public enum ExpenseCategoryField: String, AccrueField {
  case label
  case archived
  case essential
}

public enum ReceiptField: String, AccrueField {
  case blob
  case contentType = "content_type"
  case byteCount = "byte_count"
}

public enum FxRateField: String, AccrueField {
  case rate
}

public enum BudgetField: String, AccrueField {
  case name
  case currency
  case limitMinor = "limit_minor"
  case period
  case stagedLimit = "staged_limit"
  case oneOffFromMinor = "one_off_from_minor"
  case stagedOneOff = "staged_one_off"
  case createdOn = "created_on"
  case reducesForTrips = "reduces_for_trips"
}

public enum BudgetPeriodMember: String, AccrueField {
  case kind
  case from
  case through
}

public enum StagedAmountMember: String, AccrueField {
  case amountMinor = "amount_minor"
  case from
}

public enum PeriodCloseField: String, AccrueField {
  case close
}

public enum PeriodCloseMember: String, AccrueField {
  case depositedMinor = "deposited_minor"
  case currency
  case rate
  case closedOn = "closed_on"
  case spentMinor = "spent_minor"
  case limitMinor = "limit_minor"
  case medianExpenseMinor = "median_expense_minor"
}

public enum SavingsGoalField: String, AccrueField {
  case name
  case symbol
  case targetMinor = "target_minor"
  case currency
  case targetDate = "target_date"
  case rank
  case createdOn = "created_on"
  case state
}

public enum AccountSettingsField: String, AccrueField {
  case defaultCurrency = "default_currency"
  case enabledCurrencies = "enabled_currencies"
  case monthlyBudget = "monthly_budget"
  case timeZone = "time_zone"
}

public enum ExpensePresetField: String, AccrueField {
  case name
  case unitMinor = "unit_minor"
  case currency
  case category
  case merchant
  case tap
  case rank
}

public enum MoneyMember: String, AccrueField {
  case amountMinor = "amount_minor"
  case currency
}

public enum InsightScheduleField: String, AccrueField {
  case question
  case active
  case minuteOfDay = "minute_of_day"
  case setOn = "set_on"
  case setAtMinute = "set_at_minute"
}

public enum InsightField: String, AccrueField {
  case job
  case question
  case answer
  case patterns
  case suggestions
  case limitationNote = "limitation_note"
  case citations
  case model
  case promptVersion = "prompt_version"
  case createdMillis = "created_millis"
}

public enum InsightSuggestionMember: String, AccrueField {
  case kind
  case target
  case text
}
