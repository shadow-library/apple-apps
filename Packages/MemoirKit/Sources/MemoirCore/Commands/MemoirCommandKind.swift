public enum OccurrenceUse: Sendable, Hashable {
  case required
  case optional
  case none
}

public enum SettingTiming: Sendable, Hashable {
  case immediate
  /// Held until the day walk next prepares a day, which is then the first day lived under it.
  case staged

  /// With no value in force yet a staged setting applies at once.
  public func isStaged(replacingValueInForce: Bool) -> Bool {
    self == .staged && replacingValueInForce
  }
}

public enum MemoirCommandKind: String, CaseIterable, Sendable, Hashable {
  case questCreate = "quest.create"
  case questUpdate = "quest.update"
  case questDelete = "quest.delete"
  case questComplete = "quest.complete"
  case questPartial = "quest.partial"
  case questSkip = "quest.skip"
  case questPostpone = "quest.postpone"
  case questReschedule = "quest.reschedule"
  case questAttachReason = "quest.attachReason"
  case questEditLog = "quest.editLog"
  case questDeleteLog = "quest.deleteLog"
  case recoveryComplete = "recovery.complete"
  case planSetLock = "plan.setLock"
  case metricCreate = "metric.create"
  case metricUpdate = "metric.update"
  case metricDelete = "metric.delete"
  case metricRegister = "metric.register"
  case expenseCreate = "expense.create"
  case expenseUpdate = "expense.update"
  case expenseDelete = "expense.delete"
  case subscriptionCreate = "subscription.create"
  case subscriptionUpdate = "subscription.update"
  case subscriptionDelete = "subscription.delete"
  case subscriptionConfirmCycle = "subscription.confirmCycle"
  case categorySetArchived = "category.setArchived"
  case titleDisplay = "title.display"
  case cosmeticPurchase = "cosmetic.purchase"
  case cosmeticEquip = "cosmetic.equip"
  case journalSave = "journal.save"
  case mealLog = "meal.log"
  case mealLogPreset = "meal.logPreset"
  case mealSavePreset = "meal.savePreset"
  case mealPresetUpdate = "meal.preset.update"
  case mealPresetDelete = "meal.preset.delete"
  case weightSave = "weight.save"
  case sideQuestLog = "sidequest.log"
  case accountSetTimeZone = "account.setTimeZone"
  case accountSetIntensityMode = "account.setIntensityMode"
  case accountSetReturnerThreshold = "account.setReturnerThreshold"
  case receiptScan = "receipt.scan"
  case moneyNoSpend = "money.noSpend"
  case budgetClosePeriod = "budget.closePeriod"
  case goalMilestone = "goal.milestone"
  case goalBought = "goal.bought"

  public init?(_ type: CommandType) {
    guard let kind = Self.allCases.first(where: { $0.rawValue.utf8.elementsEqual(type.name.utf8) }) else { return nil }
    self = kind
  }

  public var commandType: CommandType {
    guard let type = try? CommandType(rawValue) else { preconditionFailure("\(rawValue) is a valid command type") }
    return type
  }

  public var occurrenceUse: OccurrenceUse {
    switch self {
    case .questComplete, .questPartial, .questSkip, .questPostpone, .questReschedule, .questAttachReason, .questEditLog, .questDeleteLog: .required
    case .metricRegister: .optional
    default: .none
    }
  }

  public var settingTiming: SettingTiming? {
    switch self {
    case .accountSetTimeZone, .accountSetIntensityMode: .staged
    case .accountSetReturnerThreshold: .immediate
    default: nil
    }
  }

  /// The only places an integer may appear in this type's payload: schedule minutes, counts and calendar positions, never a measurement.
  public var integerPaths: Set<String> {
    switch self {
    case .questCreate: QuestSchedule.integerPaths
    case .questUpdate: Set(QuestSchedule.integerPaths.map { "patch.\($0)" })
    case .questReschedule: ["toMin"]
    case .accountSetReturnerThreshold: ["returnerThresholdDays"]
    default: []
    }
  }
}
