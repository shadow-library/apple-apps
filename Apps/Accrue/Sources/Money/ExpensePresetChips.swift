import Accessibility
import AccrueCore
import ShadowDesignSystem
import SwiftUI

nonisolated struct ExpensePresetLogIDs: Sendable {
  let relogNote: String
  let failure: String

  static let money = ExpensePresetLogIDs(relogNote: MoneyAccessibilityID.presetsRelogNote, failure: MoneyAccessibilityID.presetsLogFailure)
}

struct ExpensePresetChips: View {
  enum Mode {
    case logs(ExpensePresetLogger, ids: ExpensePresetLogIDs, outcome: (ExpensePresetTapOutcome) -> Void)
    case fills((ExpensePrefill) -> Void)
  }

  let entries: [ExpensePresetEntry]
  let chipID: (UUID) -> String
  let mode: Mode
  @State private var asking: ExpensePresetEntry?
  @Environment(\.locale) private var locale
  @Environment(\.shadowShowToast) private var showToast

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ShadowFlowLayout {
        ForEach(entries) { entry in
          Button {
            choose(entry)
          } label: {
            Text(verbatim: ExpensePresetCopy.chip(entry.preset, locale: locale))
          }
          .buttonStyle(logger?.confirming == entry.id ? .shadowFilled : .shadowBordered)
          .disabled(logger?.isLogging == true)
          .accessibilityLabel(Text(verbatim: ExpensePresetCopy.chipSpeech(entry.preset, locale: locale)))
          .accessibilityIdentifier(chipID(entry.id))
        }
      }
      if case .logs(let logger, let ids, _) = mode {
        if let confirming = entries.first(where: { $0.id == logger.confirming }) {
          Text(verbatim: ExpensePresetCopy.relogNote(confirming.preset.name))
            .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(ids.relogNote)
        }
        if let failure = logger.failure {
          MoneyFailureMessage(failure: failure, identifier: ids.failure)
        }
      }
    }
    .sheet(item: $asking) { entry in
      ExpensePresetQuantitySheet(entry: entry, purpose: .fill) { prefill in
        if case .fills(let fill) = mode { fill(prefill) }
      }
    }
    .task(id: logger?.confirming) {
      guard let logger, logger.confirming != nil else { return }
      try? await Task.sleep(for: RelogGuard.confirmation)
      logger.endConfirm()
    }
  }

  private var logger: ExpensePresetLogger? {
    guard case .logs(let logger, _, _) = mode else { return nil }
    return logger
  }

  private func choose(_ entry: ExpensePresetEntry) {
    switch mode {
    case .fills(let fill):
      guard entry.preset.tap != .known(.asksQuantity) else {
        asking = entry
        return
      }
      fill(ExpensePrefill(entry.preset))
    case .logs(let logger, _, let outcome):
      logger.presentsToasts { showToast($0) }
      Task {
        let result = await logger.tap(entry)
        if result == .confirmRelog { AccessibilityNotification.Announcement(ExpensePresetCopy.relogNote(entry.preset.name)).post() }
        outcome(result)
      }
    }
  }
}
