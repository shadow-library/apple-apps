import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Whether Memoir has welcomed the owner on this device: on onboarding's first page, or, for a vault another device set up, once before the app.
/// Kept in this device's defaults, never synced, and cleared with the vault.
nonisolated struct MemoirWelcomeRecord {
  static let key = "\(AppIdentity.memoir.id).welcome-seen"

  let defaults: UserDefaults

  var isSeen: Bool { defaults.bool(forKey: Self.key) }

  func markSeen() {
    defaults.set(true, forKey: Self.key)
  }
}

struct MemoirWelcome<Actions: View>: View {
  @ViewBuilder let actions: Actions

  var body: some View {
    ShadowWelcome(
      mark: Image("AppMark"), title: Text("Welcome to Memoir", tableName: "Onboarding"),
      features: [
        ShadowWelcomeFeature(
          id: "quests", systemImage: "flag", title: Text("Turn habits into quests", tableName: "Onboarding"),
          message: Text("Keep the promises you make yourself, and watch your hero grow with each one you keep.", tableName: "Onboarding")),
        ShadowWelcomeFeature(
          id: "money", systemImage: "creditcard", title: Text("Keep your spending in hand", tableName: "Onboarding"),
          message: Text("Log what you spend, set budgets and save toward the things you want.", tableName: "Onboarding")),
        ShadowWelcomeFeature(
          id: "reflect", systemImage: "book.pages", title: Text("Look back on your days", tableName: "Onboarding"),
          message: Text("Keep a journal and review each week to see how it went.", tableName: "Onboarding")),
      ],
      note: Text("Choose only the parts you want. No account, no ads and no tracking.", tableName: "Onboarding"),
      identifier: OnboardingAccessibilityID.welcomeTitle
    ) {
      actions
    }
  }
}

/// The welcome for a vault this device did not set up, shown once before the app.
struct MemoirReturningWelcome: View {
  let done: () -> Void

  var body: some View {
    MemoirWelcome {
      Button(action: done) {
        Text("Continue", tableName: "Onboarding").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .keyboardShortcut(.defaultAction)
      .accessibilityIdentifier(OnboardingAccessibilityID.welcomeContinue)
    }
  }
}

/// Onboarding's first page: Get Started, the demo, and restoring an export instead of setting up.
struct OnboardingWelcome: View {
  let model: OnboardingModel
  @Bindable var restore: RestoreModel
  @Environment(\.demoEntry) private var demo

  var body: some View {
    MemoirWelcome {
      Button {
        model.start()
      } label: {
        Text("Get Started", tableName: "Onboarding").frame(maxWidth: .infinity)
      }
      .buttonStyle(.shadowFilled)
      .keyboardShortcut(.defaultAction)
      .accessibilityIdentifier(OnboardingAccessibilityID.welcomeStart)
      if let demo {
        Button {
          demo.enter()
        } label: {
          Text("Try the Demo", tableName: "Onboarding").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowBordered)
        .disabled(demo.isEntering)
        .accessibilityIdentifier(OnboardingAccessibilityID.welcomeTryDemo)
      }
      if restore.isOffered {
        Button {
          restore.isPicking = true
        } label: {
          Text("Restore from an Export…", tableName: "Onboarding")
        }
        .buttonStyle(.borderless)
        .shadowLoading(restore.stage == .reading)
        .disabled(restore.stage == .reading)
        .accessibilityIdentifier(OnboardingAccessibilityID.welcomeRestore)
      } else if restore.isEmpty, !restore.isSyncSettled {
        Text("You can restore an export once sync has checked your storage and found nothing there.", tableName: "Onboarding")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .multilineTextAlignment(.center)
          .accessibilityIdentifier(OnboardingAccessibilityID.welcomeRestoreWaiting)
      }
    }
  }
}
