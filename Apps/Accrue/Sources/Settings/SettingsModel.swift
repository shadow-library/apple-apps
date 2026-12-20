import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

nonisolated enum SettingsField: Hashable, Sendable {
  case timeZone
}

struct SettingsFailure: Equatable {
  let field: SettingsField
  let error: PresentedError
}

@MainActor
@Observable
final class SettingsModel {
  let snapshot = ReadObserver<SettingsSnapshot>()
  private(set) var today: AccrueToday?
  private(set) var saving: Set<SettingsField> = []
  var failure: SettingsFailure?

  private let context: AccrueScreenContext

  init(context: AccrueScreenContext) {
    self.context = context
  }

  var deviceZone: String { context.clock.deviceZone().identifier }

  func run() async {
    let store = context.store
    async let today: Void = followToday()
    await snapshot.run { store.observeReads { transaction in try SettingsSnapshot.load(in: transaction) } }
    await today
  }

  var account: AccountSettingsRecord? { snapshot.state.value?.record }

  var unknownZone: String? {
    guard case .unknownZone(let identifier) = today?.source else { return nil }
    return identifier
  }

  func failure(for field: SettingsField) -> PresentedError? {
    guard let failure, failure.field == field else { return nil }
    return failure.error
  }

  /// Also starts the settings record of a vault without one.
  @discardableResult
  func setTimeZone(_ identifier: String) async -> Bool {
    guard let snapshot = snapshot.state.value, snapshot != .unreadable else { return false }
    guard identifier != snapshot.record?.timeZone else { return true }
    guard !saving.contains(.timeZone) else { return false }
    saving.insert(.timeZone)
    defer { saving.remove(.timeZone) }
    failure = nil
    do {
      try await context.writer.write { _, transaction in
        guard case .absent = try AccountSettingsRecord.read(key: .accountSettings, in: transaction) else {
          _ = try AccountSettingsRecord.edit(AccrueKey.accountSettings.ref, in: &transaction) { $0.timeZone = identifier }
          return
        }
        try AccountSettingsRecord(timeZone: identifier).create(in: &transaction)
      }
      return true
    } catch {
      failure = WritingErrors.presented(error).map { SettingsFailure(field: .timeZone, error: $0) }
      return false
    }
  }

  private func followToday() async {
    do {
      for try await today in context.observeToday() { self.today = today }
    } catch {
      today = nil
    }
  }
}
