import Foundation
import ShadowCore
import ShadowStore

extension ImageField: FieldName {}

public enum ImageRole: String, CaseIterable, Sendable {
  case cover
  case character
  case scene
  /// A place, an item or anything else in the story bible that is not a character.
  case reference
}

public struct ImageRecord: RemovableRecord {
  public static let kind = NovelForgeKind.image
  public static let coverKey = "cover"

  public let key: NovelForgeKey
  public let image: String
  public var role: StoredEnum<ImageRole>
  public var entity: String?
  public var chapter: Int?
  public var blob: String
  public var contentType: String
  public var byteCount: Int
  public var caption: String?
  public var position: Int

  public init(
    novel: UUID, image: String, role: StoredEnum<ImageRole>, entity: String? = nil, chapter: Int? = nil, blob: String, contentType: String, byteCount: Int,
    caption: String? = nil, position: Int = 0
  ) {
    let image = image.precomposedStringWithCanonicalMapping
    self.image = image
    key = .imageKey(novel: novel, image: image)
    self.role = role
    self.entity = entity
    self.chapter = chapter
    self.blob = blob
    self.contentType = contentType
    self.byteCount = byteCount
    self.caption = caption
    self.position = position
  }

  public init(key: NovelForgeKey, reading reader: FieldReader<ImageField>) throws(UnreadableReason) {
    guard case .image(let image) = key.components else { throw .naturalKey(.keyMismatch(key.ref)) }
    self.init(
      novel: key.novel, image: image, role: try reader.required(.role), entity: try reader.optional(.entity), chapter: try reader.optional(.chapter),
      blob: try reader.required(.blob), contentType: try reader.required(.contentType), byteCount: try reader.required(.byteCount),
      caption: try reader.optional(.caption), position: try reader.required(.position))
  }

  public var fields: RecordFields<ImageField> {
    var fields = RecordFields<ImageField>()
    fields.put(.role, role)
    fields.put(.entity, entity)
    fields.put(.chapter, chapter)
    fields.put(.blob, blob)
    fields.put(.contentType, contentType)
    fields.put(.byteCount, byteCount)
    fields.put(.caption, caption)
    fields.put(.position, position)
    return fields
  }
}

public struct ImageEdit: Sendable, Equatable {
  public var blob: FieldChange<String> = .keep
  public var contentType: FieldChange<String> = .keep
  public var byteCount: FieldChange<Int> = .keep
  public var caption: FieldChange<String?> = .keep
  public var position: FieldChange<Int> = .keep

  public init() {}

  public var fields: RecordFields<ImageField> {
    var fields = RecordFields<ImageField>()
    fields.put(.blob, blob)
    fields.put(.contentType, contentType)
    fields.put(.byteCount, byteCount)
    fields.put(.caption, caption)
    fields.put(.position, position)
    return fields
  }
}

extension ImageRecord {
  /// The role follows the entry's type when the picture was added, so a picture is found whatever the type is now.
  public func isPicture(of entity: String) -> Bool {
    self.entity == entity && (role == .known(.character) || role == .known(.reference))
  }

  public static func ref(novel: UUID, image: String) -> EntityRef { NovelForgeKey.image(novel: novel, key: image) }

  public static func read<Transaction: StateReading & ~Copyable>(novel: UUID, image: String, in transaction: borrowing Transaction) throws(StoreError) -> RecordReading<
    ImageRecord
  > {
    try read(ref(novel: novel, image: image), in: transaction)
  }

  public static func edit(novel: UUID, image: String, _ changes: ImageEdit, in transaction: inout WriteTransaction) throws(StoreError) -> ChangeRecord {
    try edit(ref(novel: novel, image: image), changes.fields, in: &transaction)
  }

  public static func remove(novel: UUID, image: String, in transaction: inout WriteTransaction) throws(StoreError) -> ChangeRecord {
    try remove(ref(novel: novel, image: image), in: &transaction)
  }
}
