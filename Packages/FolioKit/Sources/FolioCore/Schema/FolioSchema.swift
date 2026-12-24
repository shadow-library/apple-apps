import ShadowStore
import ShadowSync

/// Version 1 is frozen in `Fixtures/schema/registry-v1.json`: adding a kind or a field raises `version` and saves a new description beside it.
public enum FolioSchema {
  public static let version = 1
  /// Raised only when an older build would misread what this one writes, never with every registry bump.
  public static let syncFloor = 1

  public static let entities: [EntitySchema] = FolioKind.allCases.map(FolioSchemaRules.schema(of:))
  public static let registry = SyncKernelSchema.registry(version: version, adding: entities)
}

enum FolioSchemaRules {
  static func schema(of kind: FolioKind) -> EntitySchema {
    EntitySchema(kind: kind.entityKind, shape: .record(fields: fields(of: kind)), syncClass: .general)
  }

  static func rule(of kind: FolioKind, field: String) -> FieldRule? { fields(of: kind)[field] }

  static func isRemovable(_ kind: FolioKind) -> Bool { fields(of: kind)[CommonField.removed.rawValue] != nil }

  private static func fields(of kind: FolioKind) -> [String: FieldRule] {
    switch kind {
    case .page: registers(PageField.self, firstWriter: [.variant, .createdAt])
    case .block: removable(registers(BlockField.self))
    case .tag: removable(registers(TagField.self))
    case .pageTag: removable(keyed(registers(PageTagField.self)))
    case .property: removable(registers(PropertyField.self, firstWriter: [.database]))
    case .option: removable(registers(OptionField.self, firstWriter: [.property]))
    case .cell: keyed(registers(CellField.self))
    case .view: removable(registers(ViewField.self, firstWriter: [.database]))
    case .template: removable(registers(TemplateField.self, firstWriter: [.variant, .root]))
    case .version: registers(VersionField.self, firstWriter: [.page, .createdAt, .reason, .title, .digest, .blockCount, .attachments, .body, .bodyBlob])
    case .conflict: removable(registers(ConflictField.self, firstWriter: [.page, .block, .place, .text, .keptAt]))
    case .settings: keyed(registers(SettingsField.self))
    }
  }

  private static func registers<Field: FolioField>(_: Field.Type, firstWriter: [Field] = []) -> [String: FieldRule] {
    Dictionary(uniqueKeysWithValues: Field.allCases.map { field in (field.rawValue, firstWriter.contains(field) ? FieldRule.firstWriterWins : .register) })
  }

  private static func keyed(_ fields: [String: FieldRule]) -> [String: FieldRule] {
    fields.merging([CommonField.naturalKey.rawValue: .firstWriterWins]) { _, _ in preconditionFailure("natural_key is declared twice") }
  }

  private static func removable(_ fields: [String: FieldRule]) -> [String: FieldRule] {
    fields.merging([CommonField.removed.rawValue: .register]) { _, _ in preconditionFailure("removed is declared twice") }
  }
}
