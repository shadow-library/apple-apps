import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

nonisolated enum SettingsField: Hashable, Sendable {
  case timeZone
  case homeCurrency
  case currencies
}

struct SettingsFailure: Equatable {
  let field: SettingsField
  let error: PresentedError
}

/// The home currency is chosen once; a second device that set it first wins and this write changes nothing.
nonisolated enum SettingsRefusal: Error {
  case homeCurrencyFixed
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

  @discardableResult
  func setTimeZone(_ identifier: String) async -> Bool {
    guard let account else { return false }
    guard identifier != account.timeZone else { return true }
    return await edit(.timeZone) { $0.timeZone = identifier }
  }

  /// Only while the vault has no settings record.
  func setHomeCurrency(_ currency: CurrencyCode) async {
    guard snapshot.state.value == .unset, !saving.contains(.homeCurrency) else { return }
    saving.insert(.homeCurrency)
    defer { saving.remove(.homeCurrency) }
    failure = nil
    do {
      try await Self.createSettings(currency, through: context.writer)
    } catch {
      failure = Self.presented(error).map { SettingsFailure(field: .homeCurrency, error: $0) }
    }
  }

  nonisolated static func createSettings(_ currency: CurrencyCode, through writer: AccrueWriter) async throws(AccrueWriteError) {
    let zone = writer.clock.deviceZone().identifier
    try await writer.write { moment, transaction in
      guard case .absent = try AccountSettingsRecord.read(key: .accountSettings, in: transaction) else { throw SettingsRefusal.homeCurrencyFixed }
      try AccountSettingsRecord(defaultCurrency: currency, enabledCurrencies: [currency], timeZone: zone).create(in: &transaction)
      _ = try HomeBudget.ensure(on: moment.today, in: &transaction)
    }
  }

  /// The home currency is always enabled.
  func setCurrency(_ currency: CurrencyCode, enabled: Bool) async {
    guard let account, currency != account.defaultCurrency, account.enabledCurrencies.contains(currency) != enabled else { return }
    await edit(.currencies) { record in
      var currencies = Set(record.enabledCurrencies)
      if enabled { currencies.insert(currency) } else { currencies.remove(currency) }
      record.enabledCurrencies = SettingsCurrencies.ordered(currencies, home: record.defaultCurrency)
    }
  }

  @discardableResult
  private func edit(_ field: SettingsField, _ change: @escaping @Sendable (inout AccountSettingsRecord) -> Void) async -> Bool {
    guard !saving.contains(field) else { return false }
    saving.insert(field)
    defer { saving.remove(field) }
    failure = nil
    do {
      try await context.writer.write { _, transaction in
        _ = try AccountSettingsRecord.edit(AccrueKey.accountSettings.ref, in: &transaction) { record in change(&record) }
      }
      return true
    } catch {
      failure = WritingErrors.presented(error).map { SettingsFailure(field: field, error: $0) }
      return false
    }
  }

  static func presented(_ error: AccrueWriteError) -> PresentedError? {
    if case .store(.aborted(let inner)) = error, inner is SettingsRefusal {
      return PresentedError(headline: String(localized: "Your home currency is already set.", table: "Settings"), detail: nil)
    }
    return WritingErrors.presented(error)
  }

  private func followToday() async {
    do {
      for try await today in context.observeToday() { self.today = today }
    } catch {
      today = nil
    }
  }
}
