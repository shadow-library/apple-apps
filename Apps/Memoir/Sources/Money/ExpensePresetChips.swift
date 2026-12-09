import Accessibility
import MemoirCore
import ShadowDesignSystem
import SwiftUI

nonisolated struct ExpensePresetLogIDs: Sendable {
  let relogNote: String
  let failure: String

  static let money = ExpensePresetLogIDs(relogNote: MoneyAccessibilityID.presetsRelogNote, failure: MoneyAccessibilityID.presetsLogFailure)
}

/// The presets as chips in the owner's order. Logging, a chip logs through the screen's logger and hands every outcome to the host, which presents the
/// quantity sheet or the filled-in form; filling, a chip hands the preset's terms for one to a form already open.
struct ExpensePresetChips: View {
  enum Mode {
    case logs(ExpensePresetLogger, ids: ExpensePresetLogIDs, outcome: (ExpensePresetTapOutcome) -> Void)
    case fills((ExpensePrefill) -> Void)
  }

  let entries: [ExpensePresetEntry]
  let chipID: (UUID) -> String
  let mode: Mode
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
          Text(verbatim: Self.relogNote(confirming.preset.name))
            .shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(ids.relogNote)
        }
        if let failure = logger.failure {
          MoneyFailureMessage(failure: failure, identifier: ids.failure)
        }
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

  private static func relogNote(_ name: String) -> String {
    String(localized: "Just logged. Select \(name) again to log a second one.", table: "Money")
  }

  private func choose(_ entry: ExpensePresetEntry) {
    switch mode {
    case .fills(let fill):
      fill(ExpensePrefill(entry.preset))
    case .logs(let logger, _, let outcome):
      logger.presentsToasts(through: showToast)
      Task {
        let result = await logger.tap(entry)
        if result == .confirmRelog { AccessibilityNotification.Announcement(Self.relogNote(entry.preset.name)).post() }
        outcome(result)
      }
    }
  }
}
