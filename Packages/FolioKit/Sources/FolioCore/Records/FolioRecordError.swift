import ShadowCore
import ShadowStore

public enum FolioUnreadable: ShadowError, Equatable {
  case wrongShape
  case identity(EntityRef)
  case missing(field: String)
  case invalid(field: String)
  case keyMismatch(EntityRef)

  public var code: String {
    switch self {
    case .wrongShape: "folio_record.wrong_shape"
    case .identity: "folio_record.identity"
    case .missing: "folio_record.missing_field"
    case .invalid: "folio_record.invalid_field"
    case .keyMismatch: "folio_record.key_mismatch"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .wrongShape: "The stored state does not have this kind's shape."
    case .identity(let ref): "\(ref.kind)/\(ref.key) does not identify a record of this kind."
    case .missing(let field): "The stored record has no \"\(field)\" field."
    case .invalid(let field): "The stored record's \"\(field)\" field has the wrong type or form."
    case .keyMismatch(let ref): "The stored natural key does not hash to \(ref.kind)/\(ref.key)."
    }
  }
}
