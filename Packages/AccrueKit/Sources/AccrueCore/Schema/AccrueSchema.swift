import ShadowAI
import ShadowJobs
import ShadowStore
import ShadowSync

/// Version 1 is frozen, so what no longer has a reader stays declared: `ac_fx_rate`, an expense's `rate` and `manual_rate`, a close's `rate` and the
/// account's currency settings, all from when amounts were converted.
public enum AccrueSchema {
  public static let version = 1
  /// The registry version below which a build stops syncing the vault (`SyncedVault.schemaFloor`): raised on purpose, only when an older build would
  /// misread what this one writes, never with every registry bump.
  public static let syncFloor = 1

  public static let entities: [EntitySchema] = AccrueKind.allCases.map(schema(of:))

  public static let registry = SyncKernelSchema.registry(version: version, adding: entities + LedgerSchema.entities + JobSchema.entities)

  private static let byKind = Dictionary(uniqueKeysWithValues: zip(AccrueKind.allCases, entities))

  static func rule(of kind: AccrueKind, field: String) -> FieldRule? {
    byKind[kind]?.rule(forField: field)
  }

  static func isRemovable(_ kind: AccrueKind) -> Bool {
    rule(of: kind, field: CommonField.removed.rawValue) != nil
  }

  private static func schema(of kind: AccrueKind) -> EntitySchema {
    switch kind {
    case .accountSettings:
      record(kind, keyed(registers(AccountSettingsField.self)))
    case .expense:
      record(kind, removable(registers(ExpenseField.self, firstWriter: [.currency, .rate, .loggedAtMillis, .cycle, .loggedZone])))
    case .expenseChange:
      EntitySchema(kind: kind.entityKind, shape: .appended, syncClass: .general)
    case .expenseCategory:
      record(kind, keyed(registers(ExpenseCategoryField.self)))
    case .expensePreset:
      record(kind, removable(registers(ExpensePresetField.self, firstWriter: [.currency])))
    case .receipt:
      record(kind, removable(registers(ReceiptField.self, firstWriter: Array(ReceiptField.allCases))))
    case .fxRate:
      record(kind, keyed(registers(FxRateField.self, firstWriter: [.rate])))
    case .subscription:
      record(kind, removable(registers(SubscriptionField.self)))
    case .budget:
      record(kind, removable(registers(BudgetField.self, firstWriter: [.currency, .createdOn])))
    case .periodClose:
      record(kind, keyed(registers(PeriodCloseField.self, firstWriter: Array(PeriodCloseField.allCases))))
    case .savingsGoal:
      record(kind, removable(registers(SavingsGoalField.self, firstWriter: [.currency, .createdOn])))
    case .insightSchedule:
      record(kind, keyed(registers(InsightScheduleField.self)))
    case .insight:
      record(kind, removable(registers(InsightField.self, firstWriter: Array(InsightField.allCases))))
    }
  }

  private static func record(_ kind: AccrueKind, _ fields: [String: FieldRule]) -> EntitySchema {
    EntitySchema(kind: kind.entityKind, shape: .record(fields: fields), syncClass: .general)
  }

  private static func registers<Field: AccrueField>(_: Field.Type, firstWriter: [Field] = []) -> [String: FieldRule] {
    Dictionary(uniqueKeysWithValues: Field.allCases.map { field in (field.rawValue, firstWriter.contains(field) ? FieldRule.firstWriterWins : .register) })
  }

  private static func keyed(_ fields: [String: FieldRule]) -> [String: FieldRule] {
    fields.merging([CommonField.naturalKey.rawValue: .firstWriterWins]) { _, _ in preconditionFailure("natural_key is declared twice") }
  }

  private static func removable(_ fields: [String: FieldRule]) -> [String: FieldRule] {
    fields.merging([CommonField.removed.rawValue: .register]) { _, _ in preconditionFailure("removed is declared twice") }
  }
}
