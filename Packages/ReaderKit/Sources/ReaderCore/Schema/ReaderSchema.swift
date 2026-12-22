import ShadowStore
import ShadowSync

public enum ReaderSchema {
  public static let version = 1
  /// Raised only when an older build would misread what this one writes, never with every registry bump.
  public static let syncFloor = 1

  public static let entities: [EntitySchema] = ReaderStoreKind.main.kinds.map(ReaderSchemaRules.schema(of:))
  public static let registry = SyncKernelSchema.registry(version: version, adding: entities)
}

public enum ReaderContentSchema {
  public static let version = 2

  public static let entities: [EntitySchema] = ReaderStoreKind.content.kinds.map(ReaderSchemaRules.schema(of:))
  public static let registry = SyncKernelSchema.registry(version: version, adding: entities)
}

enum ReaderSchemaRules {
  private static let byKind = Dictionary(uniqueKeysWithValues: ReaderKind.allCases.map { ($0, schema(of: $0)) })

  static func rule(of kind: ReaderKind, field: String) -> FieldRule? {
    byKind[kind]?.rule(forField: field)
  }

  static func isRemovable(_ kind: ReaderKind) -> Bool {
    rule(of: kind, field: CommonField.removed.rawValue) != nil
  }

  static func schema(of kind: ReaderKind) -> EntitySchema {
    switch kind {
    case .work: record(kind, removable(keyed(registers(WorkField.self))))
    case .progress: record(kind, keyed(registers(ProgressField.self)))
    case .status: record(kind, keyed(registers(StatusField.self, firstWriter: [.addedAtMillis])))
    case .shelf: record(kind, removable(registers(ShelfField.self)))
    case .bookmark: record(kind, removable(registers(BookmarkField.self, firstWriter: [.work, .chapterID, .paragraphIndex, .paragraphHash, .createdAtMillis])))
    case .source: record(kind, removable(registers(SourceField.self)))
    case .settings: record(kind, keyed(registers(SettingsField.self)))
    case .book: record(kind, removable(keyed(registers(BookField.self))))
    case .chapter: record(kind, removable(keyed(registers(ChapterField.self))))
    case .image: record(kind, removable(keyed(registers(BookImageField.self))))
    }
  }

  private static func record(_ kind: ReaderKind, _ fields: [String: FieldRule]) -> EntitySchema {
    EntitySchema(kind: kind.entityKind, shape: .record(fields: fields), syncClass: .general)
  }

  private static func registers<Field: ReaderField>(_: Field.Type, firstWriter: [Field] = []) -> [String: FieldRule] {
    Dictionary(uniqueKeysWithValues: Field.allCases.map { field in (field.rawValue, firstWriter.contains(field) ? FieldRule.firstWriterWins : .register) })
  }

  private static func keyed(_ fields: [String: FieldRule]) -> [String: FieldRule] {
    fields.merging([CommonField.naturalKey.rawValue: .firstWriterWins]) { _, _ in preconditionFailure("natural_key is declared twice") }
  }

  private static func removable(_ fields: [String: FieldRule]) -> [String: FieldRule] {
    fields.merging([CommonField.removed.rawValue: .register]) { _, _ in preconditionFailure("removed is declared twice") }
  }
}
