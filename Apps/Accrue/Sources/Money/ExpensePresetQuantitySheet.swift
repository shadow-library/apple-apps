import AccrueCore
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
      ExpensePresetQuantitySheet(entry: entry, purpose: .log(logger)) { chosen = $0 }
    }
  }

  private func openChosen() {
    logger.clearFailure()
    guard let prefill = chosen else { return }
    chosen = nil
    editDetails(prefill)
  }
}

struct ExpensePresetQuantitySheet: View {
  enum Purpose {
    case log(ExpensePresetLogger)
    /// The expense form's own preset: the form takes the total and the owner saves it there.
    case fill
  }

  let entry: ExpensePresetEntry
  let purpose: Purpose
  let use: (ExpensePrefill) -> Void
  @State private var typedText = "1"
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale

  private var preset: ExpensePresetRecord { entry.preset }

  private var logger: ExpensePresetLogger? {
    guard case .log(let logger) = purpose else { return nil }
    return logger
  }

  private var typed: Int? { Self.wholeNumber(typedText) }

  private var quantity: Int? { typed.flatMap { ExpensePresetQuantity.range.contains($0) ? $0 : nil } }

  /// Digits alone in any script, so 1.5 is refused instead of read as 1.
  static func wholeNumber(_ text: String) -> Int? {
    let digits = text.trimmingCharacters(in: .whitespaces).map(\.wholeNumberValue)
    guard !digits.isEmpty, digits.count <= 4 else { return nil }
    return digits.reduce(Int?.some(0)) { total, digit in
      guard let total, let digit, digit < 10 else { return nil }
      return total * 10 + digit
    }
  }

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

  private var isLogging: Bool { logger?.isLogging == true }

  private var canConfirm: Bool {
    guard case .success = total else { return false }
    return !isLogging
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: preset.name).shadowFont(.title3).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
        Text("How many?", tableName: "Money").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
      HStack(spacing: Spacing.space3) {
        TextField(text: $typedText, prompt: Text(verbatim: "1").shadowPrompt()) { Text("How many?", tableName: "Money") }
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
      if let failure = logger?.failure {
        MoneyFailureMessage(failure: failure, identifier: MoneyAccessibilityID.presetQuantityFailure)
      }
      if logger != nil {
        Button(action: fill) { Text("Edit Details…", tableName: "Money") }
          .buttonStyle(.shadowPlain)
          .disabled(quantity == nil || isLogging)
          .accessibilityIdentifier(MoneyAccessibilityID.presetQuantityEditDetails)
      }
      ShadowButtonRow(spacing: Spacing.space3, fillsWidth: true) {
        Button {
          dismiss()
        } label: {
          Text("Cancel", tableName: "Money").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowBordered)
        .disabled(isLogging)
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier(MoneyAccessibilityID.presetQuantityCancel)
        Button(action: confirm) {
          (logger == nil ? Text("Fill In", tableName: "Money") : Text("Log", tableName: "Money")).frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowFilled)
        .disabled(!canConfirm)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(MoneyAccessibilityID.presetQuantityLog)
      }
    }
    .padding(Spacing.space4)
    .shadowFittedDetents()
    .interactiveDismissDisabled(isLogging)
  }

  private var stepped: Binding<Int> {
    Binding(
      get: { min(max(typed ?? ExpensePresetQuantity.range.lowerBound, ExpensePresetQuantity.range.lowerBound), ExpensePresetQuantity.range.upperBound) },
      set: { typedText = String($0) })
  }

  private func fill() {
    guard let quantity else { return }
    use(ExpensePrefill(preset, quantity: quantity))
    dismiss()
  }

  private func confirm() {
    guard let quantity, canConfirm else { return }
    guard let logger else { return fill() }
    Task { if await logger.log(entry, quantity: quantity) != nil { dismiss() } }
  }
}
