import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

extension View {
  /// Edit Details opens the filled-in form only once the sheet is gone, since a push under a dismissing sheet is lost.
  func expensePresetQuantitySheet(
    _ entry: Binding<ExpensePresetEntry?>, logger: ExpensePresetLogger, editDetails: @escaping (ExpensePrefill) -> Void
  ) -> some View {
    modifier(ExpensePresetQuantityPresenter(entry: entry, logger: logger, editDetails: editDetails))
  }
}

private struct ExpensePresetQuantityPresenter: ViewModifier {
  @Binding var entry: ExpensePresetEntry?
  let logger: ExpensePresetLogger
  let editDetails: (ExpensePrefill) -> Void
  @State private var chosen: ExpensePrefill?

  func body(content: Content) -> some View {
    content.sheet(item: $entry, onDismiss: openChosen) { entry in
      ExpensePresetQuantitySheet(entry: entry, logger: logger) { chosen = $0 }
    }
  }

  private func openChosen() {
    guard let prefill = chosen else { return }
    chosen = nil
    editDetails(prefill)
  }
}

/// How many of a preset to log, with the total, or the full form filled in for that many.
struct ExpensePresetQuantitySheet: View {
  let entry: ExpensePresetEntry
  let logger: ExpensePresetLogger
  let editDetails: (ExpensePrefill) -> Void
  @State private var typed: Int? = 1
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.shadowShowToast) private var showToast

  private var preset: ExpensePresetRecord { entry.preset }

  private var quantity: Int? { typed.flatMap { ExpensePresetQuantity.range.contains($0) ? $0 : nil } }

  private var total: Result<Int64, FinanceError>? {
    guard let quantity else { return nil }
    let (product, overflow) = preset.unitMinor.multipliedReportingOverflow(by: Int64(quantity))
    let total = overflow ? Int64.max : product
    do throws(FinanceError) {
      try AmountLimits.check(total, currency: preset.currency, requiresPositive: true)
      return .success(total)
    } catch {
      return .failure(error)
    }
  }

  private var issue: String? {
    guard let total else { return WritingErrors.presented(FinanceError.quantityOutOfRange(typed ?? 0))?.headline }
    guard case .failure(let refusal) = total else { return nil }
    return WritingErrors.presented(refusal)?.headline
  }

  private var canLog: Bool {
    guard case .success = total else { return false }
    return !logger.isLogging
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      Text("How many?", tableName: "Money").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
      HStack(spacing: Spacing.space3) {
        TextField(value: $typed, format: .number) { Text("How many?", tableName: "Money") }
          .shadowField(identifier: MoneyAccessibilityID.presetQuantityField)
          #if os(iOS)
            .keyboardType(.numberPad)
          #endif
        Stepper(value: stepped, in: ExpensePresetQuantity.range) { Text("How many?", tableName: "Money") }
          .labelsHidden()
          .accessibilityIdentifier(MoneyAccessibilityID.presetQuantityStepper)
      }
      if let issue {
        ShadowValidationMessage(Text(verbatim: issue), identifier: MoneyAccessibilityID.presetQuantityIssue)
      } else if let quantity, case .success(let minor) = total {
        Text(verbatim: ExpensePresetCopy.total(preset, quantity: quantity, totalMinor: minor, locale: locale))
          .shadowFont(.body).monospacedDigit().foregroundStyle(ShadowColor.textPrimary)
          .accessibilityIdentifier(MoneyAccessibilityID.presetQuantityTotal)
      }
      if let failure = logger.failure {
        MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.presetQuantityFailure)
      }
      Button {
        guard let quantity else { return }
        editDetails(ExpensePrefill(preset, quantity: quantity))
        dismiss()
      } label: {
        Text("Edit Details…", tableName: "Money")
      }
      .buttonStyle(.shadowBordered)
      .disabled(quantity == nil || logger.isLogging)
      .accessibilityIdentifier(MoneyAccessibilityID.presetQuantityEditDetails)
    }
    .padding(Spacing.space4)
    .shadowFittedDetents()
    .shadowSheetHeader(
      Text(verbatim: preset.name), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Money"), isDisabled: logger.isLogging, identifier: MoneyAccessibilityID.presetQuantityCancel) {
        dismiss()
      },
      confirm: ShadowSheetConfirm(Text("Log", tableName: "Money"), isDisabled: !canLog, submitShortcut: true, identifier: MoneyAccessibilityID.presetQuantityLog) {
        log()
      }
    )
    .interactiveDismissDisabled(logger.isLogging)
  }

  private var stepped: Binding<Int> {
    Binding(
      get: { min(max(typed ?? ExpensePresetQuantity.range.lowerBound, ExpensePresetQuantity.range.lowerBound), ExpensePresetQuantity.range.upperBound) },
      set: { typed = $0 })
  }

  private func log() {
    guard let quantity, canLog else { return }
    logger.presentsToasts(through: showToast)
    Task { if await logger.log(entry, quantity: quantity) != nil { dismiss() } }
  }
}
