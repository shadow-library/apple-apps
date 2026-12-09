import MemoirCore
import ShadowDesignSystem
import SwiftUI

struct LogSomethingButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title: { Text("Log", tableName: "Navigation") }, icon: { Image(systemName: "square.and.pencil") })
    }
    .accessibilityIdentifier(NavigationAccessibilityID.toolbarLog)
  }
}

extension ExpensePresetLogIDs {
  static let logSheet = ExpensePresetLogIDs(relogNote: NavigationAccessibilityID.logSheetPresetsRelogNote, failure: NavigationAccessibilityID.logSheetPresetsFailure)
}

extension View {
  /// The chosen form or a preset's quantity sheet opens once the sheet is gone, since a sheet cannot present while this one is still dismissing.
  func logSomethingSheet(isPresented: Binding<Bool>, navigator: MemoirNavigator, presets: LogPresetsModel) -> some View {
    modifier(LogSomethingPresenter(isPresented: isPresented, navigator: navigator, presets: presets))
  }
}

private enum LogSomethingHandoff {
  case choice(MemoirLogChoice)
  case quantity(ExpensePresetEntry)
  case form(ExpensePrefill)
}

private struct LogSomethingPresenter: ViewModifier {
  @Binding var isPresented: Bool
  let navigator: MemoirNavigator
  let presets: LogPresetsModel
  @State private var handoff: LogSomethingHandoff?
  @State private var asking: ExpensePresetEntry?

  func body(content: Content) -> some View {
    content
      .sheet(isPresented: $isPresented, onDismiss: openHandoff) {
        LogSomethingSheet(choices: navigator.map.logChoices, presets: presets.shown(in: navigator.map), logger: presets.logger) { handoff in
          guard isPresented else { return }
          self.handoff = handoff
          isPresented = false
        }
      }
      .expensePresetQuantitySheet($asking, logger: presets.logger) { openForm($0) }
      .onChange(of: navigator.map.shows(.money)) { _, shows in if !shows { asking = nil } }
  }

  private func openHandoff() {
    presets.logger.clearFailure()
    guard let handoff else { return }
    self.handoff = nil
    switch handoff {
    case .choice(let choice): navigator.log(choice)
    case .quantity(let entry): if navigator.map.shows(.money) { asking = entry }
    case .form(let prefill): openForm(prefill)
    }
  }

  private func openForm(_ prefill: ExpensePrefill) {
    navigator.open(.money, pushing: [.money(.newExpenseFrom(prefill))])
  }
}

private struct LogSomethingSheet: View {
  let choices: [MemoirLogChoice]
  let presets: [ExpensePresetEntry]
  let logger: ExpensePresetLogger
  let close: (LogSomethingHandoff?) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      if !presets.isEmpty {
        Text("Presets", tableName: "Navigation").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
        ExpensePresetChips(
          entries: presets, chipID: { NavigationAccessibilityID.logSheetPreset($0.uuidString) }, mode: .logs(logger, ids: .logSheet, outcome: handle)
        )
        .padding(.bottom, Spacing.space2)
      }
      ForEach(choices) { choice in
        Button {
          close(.choice(choice))
        } label: {
          HStack(spacing: Spacing.space3) {
            ShadowSymbolTile(systemImage: choice.systemImage)
            Text(choice.title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(Spacing.space3)
        }
        .buttonStyle(.shadowCard)
        .disabled(logger.isLogging)
        .accessibilityIdentifier(NavigationAccessibilityID.logSheetChoice(choice.rawValue))
      }
    }
    .padding(Spacing.space4)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(NavigationAccessibilityID.logSheet)
    .shadowFittedDetents()
    .shadowSheetHeader(
      Text("Log Something", tableName: "Navigation"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Navigation"), isDisabled: logger.isLogging, identifier: NavigationAccessibilityID.logSheetCancel) {
        dismiss()
      }
    )
    .interactiveDismissDisabled(logger.isLogging)
  }

  private func handle(_ outcome: ExpensePresetTapOutcome) {
    switch outcome {
    case .logged: close(nil)
    case .asksQuantity(let entry): close(.quantity(entry))
    case .opensForm(let prefill): close(.form(prefill))
    case .confirmRelog, .ignored, .failed: return
    }
  }
}
