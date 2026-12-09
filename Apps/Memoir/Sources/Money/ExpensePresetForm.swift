import Foundation
import MemoirCore
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore

/// Creates an expense preset or edits one, optionally starting from an expense's own terms. The currency is the preset's first write: a form for an existing
/// preset shows it and never moves it. An edit writes only the fields the owner moved, so a change another device made to the rest stays.
@MainActor
@Observable
final class ExpensePresetForm {
  let options: MoneyOptions
  let format: AmountFormat
  let locale: Locale
  var name: String
  var priceText: String
  var currency: CurrencyCode
  var category: CategoryKey
  var merchant: String
  var asksQuantity: Bool
  private(set) var isSaving = false
  private(set) var failure: PresentedError?
  @ObservationIgnored let editing: ExpensePresetRecord?
  @ObservationIgnored private let opening: Fields
  @ObservationIgnored private let writer: MemoirWriter

  init(editing preset: ExpensePresetRecord? = nil, initial: ExpensePresetDraft? = nil, options: MoneyOptions, context: MemoirScreenContext, locale: Locale) {
    editing = preset
    self.options = options
    self.locale = locale
    writer = context.writer
    let format = AmountFormat(locale: locale)
    self.format = format
    let start = preset.map(ExpensePresetDraft.init) ?? initial
    let currency = start?.currency ?? options.defaultCurrency
    let fields = Fields(
      name: start?.name ?? "", priceText: start.map { MoneyText.editable($0.unitMinor, $0.currency, format: format) } ?? "", currency: currency,
      category: start?.category ?? MoneyBook.uncategorised ?? MoneyBook.builtInCategories[0], merchant: start?.merchant ?? "",
      asksQuantity: start?.tap == .known(.asksQuantity))
    opening = fields
    name = fields.name
    priceText = fields.priceText
    self.currency = fields.currency
    category = fields.category
    merchant = fields.merchant
    asksQuantity = fields.asksQuantity
  }

  var isEditing: Bool { editing != nil }

  /// A preset whose tap a newer app wrote cannot be edited here without losing it; it can still be deleted from the list.
  var isReadOnly: Bool {
    guard let editing else { return false }
    return editing.tap.known == nil
  }

  var currencies: [CurrencyCode] { options.currencies(including: currency) }

  var categories: [CategoryKey] {
    let offered = options.categories(including: category).map(\.key)
    return offered.contains(category) ? offered : [category] + offered
  }

  var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var nameIssue: String? {
    guard !name.isEmpty, trimmedName.isEmpty else { return nil }
    return String(localized: "Enter a name", table: "Money")
  }

  var price: Result<Int64, AmountInputRefusal> {
    do throws(AmountInputRefusal) {
      return .success(try AmountInput.boundedMinorUnits(priceText, currency: currency, format: format, allowsZero: false))
    } catch {
      return .failure(error)
    }
  }

  var priceIssue: String? {
    guard !priceText.trimmingCharacters(in: .whitespaces).isEmpty, case .failure(let refusal) = price else { return nil }
    return MoneyLabels.amountIssue(refusal, currency: currency, format: format, locale: locale)
  }

  var draft: ExpensePresetDraft? {
    guard case .success(let minor) = price else { return nil }
    let merchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
    return ExpensePresetDraft(
      name: trimmedName, unitMinor: minor, currency: currency, category: category, merchant: merchant.isEmpty ? nil : merchant,
      tap: .known(asksQuantity ? .asksQuantity : .logNow))
  }

  var hasChanges: Bool { fields != opening }

  var canSave: Bool {
    guard !isSaving, !isReadOnly, !trimmedName.isEmpty, draft != nil else { return false }
    return !isEditing || hasChanges
  }

  func edited() {
    failure = nil
  }

  /// The preset's id once written, or once nothing needed writing; `nil` when the write failed, with the failure shown.
  func save() async -> UUID? {
    guard canSave, let draft else { return nil }
    isSaving = true
    failure = nil
    defer { isSaving = false }
    do {
      if let editing {
        let id = editing.id
        let before = ExpensePresetDraft(editing)
        _ = try await writer.write { _, transaction in try ExpensePresetEdits.update(id, in: &transaction) { draft.apply(changedFrom: before, to: &$0) } }
        return id
      }
      let id = UUID.v7(at: writer.clock.now())
      _ = try await writer.write { _, transaction in try ExpensePresetEdits.create(draft, id: id, in: &transaction) }
      return id
    } catch {
      failure = WritingErrors.presented(error)
      return nil
    }
  }

  private var fields: Fields {
    Fields(name: name, priceText: priceText, currency: currency, category: category, merchant: merchant, asksQuantity: asksQuantity)
  }

  private nonisolated struct Fields: Equatable, Sendable {
    let name: String
    let priceText: String
    let currency: CurrencyCode
    let category: CategoryKey
    let merchant: String
    let asksQuantity: Bool
  }
}

extension MoneyOptions {
  nonisolated var defaultCurrency: CurrencyCode { home ?? currencies(including: nil).first ?? SettingsCurrencies.supported[0] }
}

extension ExpensePresetDraft {
  nonisolated fileprivate func apply(changedFrom opening: ExpensePresetDraft, to preset: inout ExpensePresetDraft) {
    if name != opening.name { preset.name = name }
    if unitMinor != opening.unitMinor { preset.unitMinor = unitMinor }
    if category != opening.category { preset.category = category }
    if merchant != opening.merchant { preset.merchant = merchant }
    if tap != opening.tap { preset.tap = tap }
  }
}
