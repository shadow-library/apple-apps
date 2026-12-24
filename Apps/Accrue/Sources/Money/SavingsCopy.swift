import AccrueCore
import Foundation

/// Savings in the owner's words, localized in `Money.xcstrings`: a tally of what months spent below the usual one, never a balance of real money.
nonisolated enum SavingsCopy {
  static var explanation: String {
    let share = (Double(SavingsRules.referenceThousandths - 1000) / 1000).formatted(.percent.precision(.fractionLength(0)))
    return String(
      localized:
        "A month that closes adds what you spent below your usual month plus \(share), and never more than the budget had left. Your usual month is the middle of the \(BudgetThresholds.typicalMonths) before it, and a new budget’s first \(BudgetThresholds.calibrationMonths) months add nothing. It’s a tally to plan with, not money in an account.",
      table: "Money")
  }

  static func repaying(_ owedMinor: Int64, currency: CurrencyCode, locale: Locale) -> String {
    String(localized: "You’ll pay back \(MoneyText.formatted(owedMinor, currency, locale: locale)) first", table: "Money")
  }

  static func available(_ balance: SavingsBalance, locale: Locale) -> String {
    String(localized: "Available to draw: \(MoneyText.formatted(balance.availableMinor, balance.currency, locale: locale))", table: "Money")
  }

  static func borrowing(_ balance: SavingsBalance, locale: Locale) -> String {
    guard let minor = balance.borrowingMinor else {
      return String(localized: "The monthly budget has no limit, so nothing can be drawn beyond what’s saved.", table: "Money")
    }
    let limit = MoneyText.formatted(minor, balance.currency, locale: locale)
    return String(localized: "Savings can go up to \(limit) below zero, as much as the monthly limit; later months pay it back first.", table: "Money")
  }

  static func pace(_ pace: SavingsPace, currency: CurrencyCode, locale: Locale) -> String {
    switch pace.state {
    case .known(let minor):
      let months = String(localized: "the last \(pace.months.count) months", table: "Money")
      return String(localized: "About \(MoneyText.formatted(minor, currency, locale: locale)) a month over \(months)", table: "Money")
    case .calibrating(let monthsLeft) where monthsLeft > 0:
      return String(localized: "A monthly pace shows once \(String(localized: "\(monthsLeft) more months", table: "Money")) have closed", table: "Money")
    case .calibrating:
      return String(localized: "A monthly pace shows once a few more months have closed", table: "Money")
    }
  }

  static func liveMonth(_ projectedMinor: Int64, currency: CurrencyCode, locale: Locale) -> String {
    String(localized: "This month is on pace to add \(MoneyText.formatted(projectedMinor, currency, locale: locale)), compared with your usual month.", table: "Money")
  }

  static func month(_ month: SavingsMonth, currency: CurrencyCode, locale: Locale) -> (title: String, amount: String) {
    let amount =
      month.depositedMinor > 0 ? MoneyText.formatted(month.depositedMinor, currency, locale: locale) : String(localized: "Nothing added", table: "Money")
    return (MoneyDates.month(month.month, locale: locale), amount)
  }
}

/// Savings goals in the owner's words, localized in `Money.xcstrings`. A forecast says what would help, never what went wrong.
nonisolated enum GoalCopy {
  /// The symbols a goal can be given; a goal synced from another device keeps one outside them.
  static let defaultSymbol = "target"

  static let symbols = [
    defaultSymbol, "bicycle", "car.fill", "airplane", "house.fill", "sofa.fill", "laptopcomputer", "iphone", "camera.fill", "headphones", "gamecontroller.fill",
    "guitars.fill", "gift.fill", "graduationcap.fill", "pawprint.fill", "tent.fill", "heart.fill",
  ]

  static func symbolName(_ symbol: String) -> String {
    switch symbol {
    case defaultSymbol: String(localized: "Target", table: "Money")
    case "bicycle": String(localized: "Bike", table: "Money")
    case "car.fill": String(localized: "Car", table: "Money")
    case "airplane": String(localized: "Travel", table: "Money")
    case "house.fill": String(localized: "Home", table: "Money")
    case "sofa.fill": String(localized: "Furniture", table: "Money")
    case "laptopcomputer": String(localized: "Computer", table: "Money")
    case "iphone": String(localized: "Phone", table: "Money")
    case "camera.fill": String(localized: "Camera", table: "Money")
    case "headphones": String(localized: "Headphones", table: "Money")
    case "gamecontroller.fill": String(localized: "Games", table: "Money")
    case "guitars.fill": String(localized: "Music", table: "Money")
    case "gift.fill": String(localized: "Gift", table: "Money")
    case "graduationcap.fill": String(localized: "Learning", table: "Money")
    case "pawprint.fill": String(localized: "Pet", table: "Money")
    case "tent.fill": String(localized: "Outdoors", table: "Money")
    case "heart.fill": String(localized: "Something special", table: "Money")
    default: String(localized: "Goal", table: "Money")
    }
  }

  /// Whole percent, rounded down, so a goal never reads as further along than it is.
  static func percent(_ thousandths: Int, locale: Locale) -> String {
    (Double(thousandths / 10) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
  }

  static func saved(_ share: GoalShare, locale: Locale) -> String {
    String(localized: "\(percent(share.progressThousandths, locale: locale)) saved", table: "Money")
  }

  static func filled(_ share: GoalShare, locale: Locale) -> String {
    let currency = share.goal.currency
    return String(
      localized: "\(MoneyText.formatted(share.filledMinor, currency, locale: locale)) of \(MoneyText.formatted(share.goal.targetMinor, currency, locale: locale))",
      table: "Money")
  }

  static func amounts(_ share: GoalShare, locale: Locale) -> String {
    let currency = share.goal.currency
    guard share.remainingMinor > 0 else { return filled(share, locale: locale) }
    let filled = MoneyText.formatted(share.filledMinor, currency, locale: locale)
    let target = MoneyText.formatted(share.goal.targetMinor, currency, locale: locale)
    return String(localized: "\(filled) of \(target), \(MoneyText.formatted(share.remainingMinor, currency, locale: locale)) to go", table: "Money")
  }

  /// What savings hold for the goal now, when its purchases already drew some of it.
  static func held(_ share: GoalShare, locale: Locale) -> String? {
    guard share.drawnMinor > 0 else { return nil }
    let currency = share.goal.currency
    return String(
      localized:
        "\(MoneyText.formatted(share.shareMinor, currency, locale: locale)) held for it now; \(MoneyText.formatted(share.drawnMinor, currency, locale: locale)) already spent on it",
      table: "Money")
  }

  static func targetDate(_ goal: SavingsGoalRecord, locale: Locale) -> String? {
    goal.targetDate.map { String(localized: "Target date \(MoneyDates.text($0, locale: locale))", table: "Money") }
  }

  /// The forecast line every state has, the plan's copy.
  static func forecast(
    _ forecast: GoalForecast, today: LocalDate, currency: CurrencyCode, cause: (UUID) -> String?, category: (CategoryKey) -> String, locale: Locale
  ) -> String {
    self.forecast(
      forecast.state, eta: forecast.eta, target: forecast.need?.target, leverEta: forecast.lever?.eta, today: today, currency: currency, cause: cause,
      category: category, locale: locale)
  }

  /// `eta` is when the goal arrives at the pace, `target` its target date, `leverEta` when it would arrive with its lever.
  static func forecast(
    _ state: GoalForecastState, eta: LocalDate?, target: LocalDate?, leverEta: LocalDate?, today: LocalDate, currency: CurrencyCode, cause: (UUID) -> String?,
    category: (CategoryKey) -> String, locale: Locale
  ) -> String {
    func money(_ minor: Int64) -> String { MoneyText.formatted(minor, currency, locale: locale) }
    func month(_ day: LocalDate) -> String { MoneyDates.month(day, locale: locale) }
    switch state {
    case .onTrack(let eta):
      return String(localized: "On track for around \(month(eta)).", table: "Money")
    case .aheadOfTarget(let eta, let target):
      return String(localized: "Ahead of your date: around \(month(eta)), before \(MoneyDates.text(target, locale: locale)).", table: "Money")
    case .behind(let perMonth, let perDay):
      guard let target else {
        return String(localized: "It needs about \(money(perMonth)) more a month, about \(money(perDay)) a day.", table: "Money")
      }
      guard target > today else { return String(localized: "Due today, \(money(perDay)) short.", table: "Money") }
      let date = MoneyDates.text(target, locale: locale)
      guard target.monthIndex > today.monthIndex else {
        return String(localized: "To reach it by \(date), it needs about \(money(perDay)) more a day.", table: "Money")
      }
      return String(localized: "To reach it by \(date), it needs about \(money(perMonth)) more a month, about \(money(perDay)) a day.", table: "Money")
    case .lever(let key, let monthsSooner):
      let share = (Double(SavingsRules.leverThousandths) / 1000).formatted(.percent.precision(.fractionLength(0)).locale(locale))
      let sooner = String(localized: "about \(monthsSooner) months", table: "Money")
      guard let eta = leverEta else {
        return String(localized: "Spending \(share) less on \(category(key)) could bring it \(sooner) sooner.", table: "Money")
      }
      return String(localized: "Spending \(share) less on \(category(key)) could bring it \(sooner) sooner, to around \(month(eta)).", table: "Money")
    case .noPace:
      return String(localized: "Recent months added nothing to savings, so there’s no estimate yet. The next month that does starts it moving.", table: "Money")
    case .calibrating(let monthsLeft) where monthsLeft > 0:
      let months = String(localized: "\(monthsLeft) more months", table: "Money")
      return String(localized: "An estimate comes once budgets have closed \(months).", table: "Money")
    case .calibrating:
      return String(localized: "An estimate comes once budgets have closed a few more months.", table: "Money")
    case .pushedBack(let days, let id):
      let later = String(localized: "about \(days) days", table: "Money")
      let eta = eta.map(month) ?? ""
      guard let title = cause(id) else {
        return String(localized: "A draw on savings this month moves it \(later) later, to around \(eta).", table: "Money")
      }
      return String(localized: "“\(title)” drew on savings this month, so it moves \(later) later, to around \(eta).", table: "Money")
    case .repaying(let owed):
      return String(localized: "Savings pay back \(money(owed)) first, then this goal starts filling.", table: "Money")
    case .reached(let buyFrom) where buyFrom <= today:
      return String(localized: "Reached. You can buy it whenever you’re ready.", table: "Money")
    case .reached(let buyFrom):
      return String(localized: "Reached. You can buy it from \(MoneyDates.text(buyFrom, locale: locale)), after its cooling-off.", table: "Money")
    }
  }

  /// The target date's need under a forecast that doesn't already ask for more; nil without one.
  static func need(beside forecast: GoalForecast, currency: CurrencyCode, locale: Locale) -> String? {
    if case .behind = forecast.state { return nil }
    guard let need = forecast.need, need.perMonthMinor > 0 else { return nil }
    return self.need(need, currency: currency, locale: locale)
  }

  /// What a goal with a target date needs to arrive on it: a month and a day, or only a day once its month has come.
  static func need(_ need: GoalTargetNeed, currency: CurrencyCode, locale: Locale) -> String {
    let month = MoneyText.formatted(need.perMonthMinor, currency, locale: locale)
    let day = MoneyText.formatted(need.perDayMinor, currency, locale: locale)
    let target = MoneyDates.text(need.target, locale: locale)
    guard need.daysLeft > 1 else { return String(localized: "Due today, \(day) short.", table: "Money") }
    guard need.monthsLeft > 0 else { return String(localized: "By \(target): about \(day) a day", table: "Money") }
    return String(localized: "By \(target): \(month) a month, about \(day) a day", table: "Money")
  }

  /// The estimate in a few words, for a chip read aloud.
  static func short(_ forecast: GoalForecast?, locale: Locale) -> String? {
    guard let forecast else { return nil }
    if case .reached = forecast.state { return String(localized: "reached", table: "Money") }
    return forecast.eta.map { String(localized: "around \(MoneyDates.month($0, locale: locale))", table: "Money") }
  }

  /// "New bike, 45% saved, around April 2027".
  static func accessibilityLabel(_ share: GoalShare, forecast: GoalForecast?, locale: Locale) -> String {
    [share.goal.name, saved(share, locale: locale), short(forecast, locale: locale)].compactMap(\.self).joined(separator: ", ")
  }

  static func state(_ goal: SavingsGoalRecord) -> String? {
    switch goal.state {
    case .known(.active): return nil
    case .known(.bought): return String(localized: "Bought", table: "Money")
    case .known(.abandoned): return String(localized: "Stopped", table: "Money")
    case .unknown: return String(localized: "Update Shadow Accrue to see this goal’s state", table: "Money")
    }
  }

  static func limit(_ maximum: Int) -> String {
    String(localized: "Up to \(maximum) goals fill at once in each currency, in the order you put them. Buy one or stop saving for one to start another.", table: "Money")
  }

  static func buyFrom(_ day: LocalDate, locale: Locale) -> String {
    String(localized: "This goal can be bought from \(MoneyDates.text(day, locale: locale)), a few days after it was made.", table: "Money")
  }

  static var fillOrder: String {
    String(localized: "Savings fill goals from the top. Touch and hold a goal to change the order.", table: "Money")
  }

  static var purchased: String {
    String(localized: "Its purchase is logged. Mark it as bought to finish the goal.", table: "Money")
  }

  static var boughtWarning: String {
    String(localized: "It moves to the bought goals for good, and what it held beyond the expenses that bought it goes back to savings. You can’t undo this.", table: "Money")
  }

  static func identifier(of notice: GoalActionNotice) -> String {
    switch notice {
    case .bought: MoneyAccessibilityID.goalNoticeBought
    case .abandoned: MoneyAccessibilityID.goalNoticeSetAside
    case .deleted: MoneyAccessibilityID.goalNoticeDeleted
    }
  }

  static func notice(_ notice: GoalActionNotice) -> String {
    switch notice {
    case .bought: String(localized: "Bought. What it didn’t use goes back to savings.", table: "Money")
    case .abandoned: String(localized: "Stopped. What it held goes back to savings for the other goals.", table: "Money")
    case .deleted: String(localized: "Deleted.", table: "Money")
    }
  }
}
