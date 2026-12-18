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
  /// Add Expense and the presets above the tab bar, on every tab's root; a pushed screen has its own work, so the bar leaves.
  func quickAdd(_ model: QuickAddModel, navigator: AccrueNavigator, toasts: ShadowToastCenter?) -> some View {
    modifier(QuickAddPresenter(model: model, navigator: navigator, toasts: toasts))
  }
}

private struct QuickAddPresenter: ViewModifier {
  let model: QuickAddModel
  let navigator: AccrueNavigator
  let toasts: ShadowToastCenter?
  @State private var asking: ExpensePresetEntry?

  func body(content: Content) -> some View {
    accessory(content)
      .expensePresetQuantitySheet($asking, logger: model.logger) { navigator.push(.money(.newExpenseFrom($0))) }
      .task { await model.run() }
  }

  @ViewBuilder
  private func accessory(_ content: Content) -> some View {
    #if os(iOS)
      if #available(iOS 26.1, *) {
        content.tabViewBottomAccessory(isEnabled: navigator.isAtTabRoot) { bar }
      } else {
        content.tabViewBottomAccessory { bar }
      }
    #else
      content
    #endif
  }

  #if os(iOS)
    private var bar: some View {
      QuickAddBar(entries: model.presets.state.value ?? [], logger: model.logger, toasts: toasts) {
        navigator.push(.money(.newExpense))
      } outcome: { outcome in
        switch outcome {
        case .asksQuantity(let entry): asking = entry
        case .opensForm(let prefill): navigator.push(.money(.newExpenseFrom(prefill)))
        case .logged, .confirmRelog, .ignored, .failed: return
        }
      }
    }
  #endif
}

#if os(iOS)
  private struct QuickAddBar: View {
    let entries: [ExpensePresetEntry]
    let logger: ExpensePresetLogger
    let toasts: ShadowToastCenter?
    let add: () -> Void
    let outcome: (ExpensePresetTapOutcome) -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
      HStack(spacing: Spacing.space3) {
        Button(action: add) {
          Label(title: { Text("Add Expense", tableName: "Navigation") }, icon: { Image(systemName: "plus.circle.fill") }).shadowFont(.headline)
        }
        .accessibilityIdentifier(NavigationAccessibilityID.quickAddExpense)
        if placement != .inline, !entries.isEmpty {
          ScrollView(.horizontal, showsIndicators: false) {
            ExpensePresetChips(
              entries: entries, chipID: { NavigationAccessibilityID.quickAddPreset($0.uuidString) }, mode: .logs(logger, ids: .quickAdd, outcome: outcome), layout: .row,
              toasts: toasts)
          }
        } else {
          Spacer(minLength: 0)
        }
      }
      .padding(.horizontal, Spacing.space4)
    }
  }
#endif

extension ExpensePresetLogIDs {
  static let quickAdd = ExpensePresetLogIDs(relogNote: NavigationAccessibilityID.quickAddRelogNote, failure: NavigationAccessibilityID.quickAddFailure)
}
