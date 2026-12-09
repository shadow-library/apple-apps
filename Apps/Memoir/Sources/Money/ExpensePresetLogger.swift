import Foundation
import MemoirCore
import Observation
import ShadowAppShell
import ShadowCore
import ShadowDesignSystem
import ShadowStore

/// A new expense's fields taken from a preset, for the expense form to open with. The amount is nil when the unit price times the quantity overflows.
nonisolated struct ExpensePrefill: Hashable, Sendable {
  let amountMinor: Int64?
  let currency: CurrencyCode
  let category: CategoryKey
  let merchant: String?
  let note: String?

  init(amountMinor: Int64?, currency: CurrencyCode, category: CategoryKey, merchant: String?, note: String?) {
    self.amountMinor = amountMinor
    self.currency = currency
    self.category = category
    self.merchant = merchant
    self.note = note
  }

  init(_ preset: ExpensePresetRecord, quantity: Int = 1) {
    let (product, overflow) = preset.unitMinor.multipliedReportingOverflow(by: Int64(quantity))
    self.init(
      amountMinor: overflow ? nil : product, currency: preset.currency, category: preset.category, merchant: preset.merchant,
      note: ExpensePresetCopy.note(preset.name, quantity: quantity))
  }
}

nonisolated enum ExpensePresetCopy {
  /// Stored as the expense's note, so it is written in the owner's language when they log.
  static func note(_ name: String, quantity: Int) -> String {
    quantity == 1 ? name : String(localized: "\(quantity) × \(name)", table: "Money")
  }

  static func chip(_ preset: ExpensePresetRecord, locale: Locale) -> String {
    let price = MoneyText.formatted(preset.unitMinor, preset.currency, locale: locale)
    guard asksQuantity(preset) else { return String(localized: "\(preset.name) · \(price)", table: "Money") }
    return String(localized: "\(preset.name) · \(price) each", table: "Money")
  }

  /// VoiceOver reads the middle dot aloud on some verbosity settings, so the spoken label pauses with a comma instead.
  static func chipSpeech(_ preset: ExpensePresetRecord, locale: Locale) -> String {
    let price = MoneyText.formatted(preset.unitMinor, preset.currency, locale: locale)
    guard asksQuantity(preset) else { return String(localized: "\(preset.name), \(price)", table: "Money") }
    return String(localized: "\(preset.name), \(price) each", table: "Money")
  }

  static func total(_ preset: ExpensePresetRecord, quantity: Int, totalMinor: Int64, locale: Locale) -> String {
    let unit = MoneyText.formatted(preset.unitMinor, preset.currency, locale: locale)
    let total = MoneyText.formatted(totalMinor, preset.currency, locale: locale)
    return String(localized: "\(quantity) × \(unit) = \(total)", table: "Money")
  }

  private static func asksQuantity(_ preset: ExpensePresetRecord) -> Bool {
    preset.tap == .known(.asksQuantity)
  }
}

enum ExpensePresetTapOutcome: Equatable {
  case logged(UUID)
  /// The same preset was logged a moment ago: a second tap within the window logs another one.
  case confirmRelog
  case asksQuantity(ExpensePresetEntry)
  /// The preset's currency or category is no longer offered, or its tap is one this build does not know, so the owner checks the expense first.
  case opensForm(ExpensePrefill)
  case ignored
  case failed
}

/// Logs expenses from presets for one screen: one at a time, behind the `RelogGuard`, each announced by a toast whose Undo deletes the expense.
@MainActor
@Observable
final class ExpensePresetLogger {
  private(set) var logging: UUID?
  private(set) var failure: PresentedError?
  private var relog = RelogGuard()
  @ObservationIgnored private let context: MemoirScreenContext
  @ObservationIgnored private let uptime: @Sendable () -> ContinuousClock.Instant
  @ObservationIgnored private var showsToast: (ShadowToast) -> Void = { _ in }

  init(context: MemoirScreenContext, uptime: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }) {
    self.context = context
    self.uptime = uptime
  }

  var isLogging: Bool { logging != nil }

  var confirming: UUID? { relog.confirming }

  /// The toast presenter the next log and its Undo report to; a view passes its environment's before it logs.
  func presentsToasts(through action: ShadowShowToastAction) {
    showsToast = { action($0) }
  }

  func tap(_ entry: ExpensePresetEntry) async -> ExpensePresetTapOutcome {
    guard logging == nil else { return .ignored }
    failure = nil
    guard entry.readiness == .ready, let tap = entry.preset.tap.known else {
      relog.endConfirm()
      return .opensForm(ExpensePrefill(entry.preset))
    }
    switch tap {
    case .asksQuantity:
      relog.endConfirm()
      return .asksQuantity(entry)
    case .logNow:
      switch relog.decide(entry.id, at: uptime()) {
      case .ignore: return .ignored
      case .confirm: return .confirmRelog
      case .log: break
      }
      guard let expense = await log(entry, quantity: 1) else { return .failed }
      relog.logged(entry.id, at: uptime())
      return .logged(expense)
    }
  }

  /// The expense's id once written, with its toast shown; nil when another log is writing or this one failed, with the failure in `failure`.
  func log(_ entry: ExpensePresetEntry, quantity count: Int) async -> UUID? {
    guard logging == nil else { return nil }
    failure = nil
    let quantity: ExpensePresetQuantity
    do throws(FinanceError) {
      quantity = try ExpensePresetQuantity(count)
    } catch {
      failure = WritingErrors.presented(error)
      return nil
    }
    logging = entry.id
    defer { logging = nil }
    do {
      let now = context.clock.now()
      let zone = context.clock.deviceZone()
      let millis = MemoirClock.millis(now)
      let day: LocalDate
      if let deviceDay = MoneyDates.localDate(millis: millis, in: zone) { day = deviceDay } else { day = try await context.today().date }
      let id = UUID.v7(at: now)
      let preset = entry.id
      _ = try await context.writer.write { issuer, transaction in
        try ExpensePresetLog.log(
          preset, quantity: quantity, id: id, on: day, loggedAtMillis: millis, zone: zone.identifier,
          note: { ExpensePresetCopy.note($0.name, quantity: quantity.value) }, issuer: issuer, in: &transaction)
      }
      showsToast(loggedToast(name: entry.preset.name, expense: id))
      return id
    } catch {
      failure = WritingErrors.presented(error)
      return nil
    }
  }

  /// Deletes the expense a log wrote; one already deleted, here or on another device, is left as it is.
  @discardableResult
  func undo(_ expense: UUID) async -> Bool {
    do {
      try await context.writer.write { issuer, transaction in
        guard case .readable(let entry) = try ExpenseRecord.read(id: expense, in: transaction), !entry.isRemoved else { return }
        try ExpenseEdits.delete(expense, issuer: issuer, in: &transaction)
      }
      return true
    } catch {
      if let failure = WritingErrors.presented(error) {
        showsToast(ShadowToast(LocalizedStringResource("\(failure.headline)", table: "Money"), intent: .danger))
      }
      return false
    }
  }

  func endConfirm() {
    relog.endConfirm()
  }

  func loggedToast(name: String, expense: UUID) -> ShadowToast {
    let button = ShadowToastButton(LocalizedStringResource("Undo", table: "Money"), identifier: MoneyAccessibilityID.presetToastUndo) {
      Task { await self.undo(expense) }
    }
    return ShadowToast(LocalizedStringResource("\(name) logged.", table: "Money"), intent: .success, action: button)
  }
}
