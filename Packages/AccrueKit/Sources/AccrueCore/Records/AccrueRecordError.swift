import ShadowCore
import ShadowStore

public enum AccrueUnreadable: ShadowError, Equatable {
  case wrongShape
  case identity(EntityRef)
  case missing(field: String)
  case invalid(field: String)
  case unexpected(field: String)
  case keyMismatch(EntityRef)

  public var code: String {
    switch self {
    case .wrongShape: "accrue_record.wrong_shape"
    case .identity: "accrue_record.identity"
    case .missing: "accrue_record.missing_field"
    case .invalid: "accrue_record.invalid_field"
    case .unexpected: "accrue_record.unexpected_field"
    case .keyMismatch: "accrue_record.key_mismatch"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .wrongShape: "The stored state does not have this kind's shape."
    case .identity(let ref): "\(ref.kind)/\(ref.key) does not identify a record of this kind."
    case .missing(let field): "The stored record has no \"\(field)\" field."
    case .invalid(let field): "The stored record's \"\(field)\" field has the wrong type or form."
    case .unexpected(let field): "The stored item carries \"\(field)\", which this kind does not have."
    case .keyMismatch(let ref): "The stored natural key does not hash to \(ref.kind)/\(ref.key)."
    }
  }
}

public enum AccrueRecordError: ShadowError {
  case store(StoreError)
  case absent(EntityRef)
  case unreadable(EntityRef, AccrueUnreadable)
  case firstWriterField(kind: String, field: String)
  case identityChanged(EntityRef)
  case conflictingItem(EntityRef)

  public var code: String {
    switch self {
    case .store: "accrue_record.store"
    case .absent: "accrue_record.absent"
    case .unreadable: "accrue_record.unreadable"
    case .firstWriterField: "accrue_record.first_writer_field"
    case .identityChanged: "accrue_record.identity_changed"
    case .conflictingItem: "accrue_record.conflicting_item"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .store(let error): "The store refused the write: \(error.errorDescription ?? error.code)"
    case .absent(let ref): "\(ref.kind)/\(ref.key) is not in the store."
    case .unreadable(let ref, let reason): "\(ref.kind)/\(ref.key) cannot be read: \(reason.errorDescription ?? reason.code)"
    case .firstWriterField(let kind, let field): "\(kind).\(field) keeps its first value; an edit cannot change it."
    case .identityChanged(let ref): "An edit of \(ref.kind)/\(ref.key) changed what identifies it."
    case .conflictingItem(let ref): "\(ref.kind)/\(ref.key) already holds a different item."
    }
  }
}
