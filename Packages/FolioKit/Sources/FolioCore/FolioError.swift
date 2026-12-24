import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// Every failure of the core. An area adds its own codes and makers in an extension beside its code, and a screen matches `code`.
public struct FolioError: ShadowError, Equatable {
  public struct Code: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
      self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
      rawValue = value
    }
  }

  public let reason: Code
  public let detail: String
  public let cause: (any Error)?

  public init(_ reason: Code, _ detail: String, cause: (any Error)? = nil) {
    self.reason = reason
    self.detail = detail
    self.cause = cause
  }

  public var code: String { reason.rawValue }
  public var errorDescription: String? { detail }

  public static func == (lhs: FolioError, rhs: FolioError) -> Bool { lhs.reason == rhs.reason && lhs.detail == rhs.detail }
}

extension FolioError.Code {
  public static let store: Self = "folio.store"
  public static let blob: Self = "folio.blob"
  public static let blobTooLarge: Self = "folio.blob_too_large"
  public static let blobAbsent: Self = "folio.blob_absent"
  public static let absent: Self = "folio.absent"
  public static let unreadable: Self = "folio.unreadable"
  public static let invalidRecord: Self = "folio.invalid_record"
  public static let firstWriterField: Self = "folio.first_writer_field"
  public static let newerVault: Self = "folio.newer_vault"
}

extension FolioError {
  public static func absent(_ ref: EntityRef) -> FolioError { FolioError(.absent, "\(ref.kind)/\(ref.key) is not in the workspace.") }

  static func unreadable(_ ref: EntityRef, _ cause: FolioUnreadable) -> FolioError {
    FolioError(.unreadable, "\(ref.kind)/\(ref.key) cannot be read: \(cause.errorDescription ?? cause.code)", cause: cause)
  }

  static func invalidRecord(_ ref: EntityRef, _ cause: FolioUnreadable) -> FolioError {
    FolioError(.invalidRecord, "\(ref.kind)/\(ref.key) would be written in a form no build can read: \(cause.errorDescription ?? cause.code)", cause: cause)
  }

  static func firstWriterField(kind: FolioKind, field: String) -> FolioError {
    FolioError(.firstWriterField, "\(kind.rawValue).\(field) keeps its first value; an edit cannot change it.")
  }

  /// Unwraps what a store passes on from a transaction body, so that the body's own error reaches the caller.
  public static func wrapping(_ error: any Error) -> FolioError {
    switch error {
    case let error as FolioError: return error
    case StoreError.aborted(let inner): return wrapping(inner)
    case let error as StoreError: return FolioError(.store, error.errorDescription ?? error.code, cause: error)
    case let error as BlobError:
      if case .tooLarge = error { return FolioError(.blobTooLarge, error.errorDescription ?? error.code, cause: error) }
      return FolioError(.blob, error.errorDescription ?? error.code, cause: error)
    case let error as any ShadowError: return FolioError(Code(rawValue: error.code), error.errorDescription ?? error.code, cause: error)
    default: return FolioError(.store, String(describing: type(of: error)), cause: error)
    }
  }
}
