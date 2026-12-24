import Accessibility
import AccrueCore
import Observation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

@MainActor
@Observable
final class QuickAddModel {
  let presets = MoneyFeed<[ExpensePresetEntry]>()
  let logger: ExpensePresetLogger
  @ObservationIgnored private let context: AccrueScreenContext

  init(context: AccrueScreenContext) {
    self.context = context
    logger = ExpensePresetLogger(context: context)
  }

  func run() async {
    defer { presets.stop() }
    await presets.consume(ExpensePresetReads.observe(in: context.store))
  }
}

extension View {
  /// A round Add Expense button over the bottom corner, with room under the last row to scroll clear of it.
  func quickAdd(_ model: QuickAddModel, navigator: AccrueNavigator, toasts: ShadowToastCenter?) -> some View {
    contentMargins(.bottom, QuickAddButton.size + Spacing.space6, for: .scrollContent)
      .overlay(alignment: .bottomTrailing) { QuickAddButton(model: model, navigator: navigator, toasts: toasts).padding(Spacing.space4) }
  }
}

/// A tap opens the expense form; holding it lists the presets.
private struct QuickAddButton: View {
  static let size = ShadowMetrics.controlTouchLg

  let model: QuickAddModel
  let navigator: AccrueNavigator
  let toasts: ShadowToastCenter?
  @State private var asking: ExpensePresetEntry?
  @Environment(\.locale) private var locale

  var body: some View {
    let entries = model.presets.state.value ?? []
    Group {
      if entries.isEmpty {
        Button(action: add) { symbol }
      } else {
        Menu {
          ForEach(entries) { entry in item(entry) }.shadowMenuContent()
        } label: {
          symbol
        } primaryAction: {
          add()
        }
        .menuOrder(.fixed)
        .accessibilityHint(Text("Touch and hold for presets.", tableName: "Navigation"))
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Add Expense", tableName: "Navigation"))
    .accessibilityIdentifier(NavigationAccessibilityID.quickAddExpense)
    .expensePresetQuantitySheet($asking, logger: model.logger) { navigator.push(.money(.newExpenseFrom($0))) }
    .task(id: model.logger.confirming) {
      guard model.logger.confirming != nil else { return }
      try? await Task.sleep(for: RelogGuard.confirmation)
      model.logger.endConfirm()
    }
  }

  private var symbol: some View {
    Image(systemName: "plus")
      .shadowFont(.title2)
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .frame(width: Self.size, height: Self.size)
      .contentShape(Circle())
      .shadowGlass(.prominent.interactive(), in: Circle())
  }

  private func item(_ entry: ExpensePresetEntry) -> some View {
    Button {
      Task { await log(entry) }
    } label: {
      Text(verbatim: ExpensePresetCopy.chip(entry.preset, locale: locale))
    }
    .accessibilityLabel(Text(verbatim: ExpensePresetCopy.chipSpeech(entry.preset, locale: locale)))
    .accessibilityIdentifier(NavigationAccessibilityID.quickAddPreset(entry.id.uuidString))
  }

  private func add() {
    navigator.push(.money(.newExpense))
  }

  private func log(_ entry: ExpensePresetEntry) async {
    model.logger.presentsToasts { toasts?.show($0) }
    switch await model.logger.tap(entry) {
    case .asksQuantity(let entry): asking = entry
    case .opensForm(let prefill): navigator.push(.money(.newExpenseFrom(prefill)))
    case .confirmRelog: toasts?.show(ShadowToast(LocalizedStringResource("\(ExpensePresetCopy.relogNote(entry.preset.name))", table: "Money")))
    case .failed:
      guard let failure = model.logger.failure else { return }
      toasts?.show(ShadowToast(LocalizedStringResource("\(failure.headline)", table: "Money"), intent: .danger))
    case .logged, .ignored: return
    }
  }
}
