import AccrueCore
import Foundation
import ShadowCore
import ShadowStore

nonisolated enum AccrueWriteError: DomainFailure {
  case finance(FinanceError)
  case record(AccrueRecordError)
  case clock(CalendarError)
  case store(StoreError)
  /// The task that wrote was cancelled, as when its screen went away; nothing was written and there is nothing to show.
  case cancelled

  var code: String {
    switch self {
    case .finance(let error): error.code
    case .record(let error): error.code
    case .clock(let error): error.code
    case .store(let error): error.code
    case .cancelled: "accrue_write.cancelled"
    }
  }

  var errorDescription: String? {
    switch self {
    case .finance(let error): error.errorDescription
    case .record(let error): error.errorDescription
    case .clock(let error): error.errorDescription
    case .store(let error): error.errorDescription
    case .cancelled: "The write was cancelled before it finished."
    }
  }

  var storeFailure: StoreError? {
    switch self {
    case .store(let error), .record(.store(let error)): error
    case .finance, .record, .clock, .cancelled: nil
    }
  }

  /// GRDB reports a cancelled task's access, an interrupted statement included, only as `CancellationError` (`Database+Statements.swift`), which the
  /// store wraps as `.aborted`.
  init(_ error: StoreError) {
    switch error {
    case .aborted(let inner as AccrueWriteError): self = inner
    case .aborted(is CancellationError): self = .cancelled
    case .aborted(let inner as FinanceError): self = .finance(inner)
    case .aborted(let inner as AccrueRecordError): self = .record(inner)
    case .aborted(let inner as CalendarError): self = .clock(inner)
    default: self = .store(error)
    }
  }
}

/// How screens write: each call is one write, at the trusted now on the account's day as that write sees its zone; anything the closure throws rolls
/// back the whole of it.
nonisolated struct AccrueWriter: Sendable {
  let store: VaultStore
  let clock: AccrueClock

  func write<T: Sendable>(_ body: @Sendable (EditMoment, inout WriteTransaction) throws -> T) async throws(AccrueWriteError) -> T {
    do {
      return try await store.write { transaction in
        try body(try EditMoment.read(clock.now(), device: clock.deviceZone(), in: transaction), &transaction)
      }
    } catch {
      throw AccrueWriteError(error)
    }
  }
}
