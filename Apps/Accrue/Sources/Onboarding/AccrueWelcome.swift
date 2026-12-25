import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Whether Shadow Accrue has welcomed the owner on this device: on onboarding's first page, or, for a vault another device set up, once before the app.
/// Kept in this device's defaults, never synced, and cleared with the vault.
nonisolated struct AccrueWelcomeRecord {
  static let key = "\(AppIdentity.accrue.id).welcome-seen"

  let defaults: UserDefaults

  var isSeen: Bool { defaults.bool(forKey: Self.key) }

  func markSeen() {
    defaults.set(true, forKey: Self.key)
  }
}

struct AccrueWelcome<Actions: View>: View {
  @ViewBuilder let actions: Actions

  var body: some View {
    ShadowWelcome(
      mark: Image("AppMark"), title: Text("Welcome to Shadow Accrue", tableName: "Onboarding"),
      features: [
        ShadowWelcomeFeature(
          id: "expenses", systemImage: "creditcard", title: Text("Log what you spend", tableName: "Onboarding"),
          message: Text("One tap for what you buy often, a photo for a receipt, and a budget for each currency you bank in.", tableName: "Onboarding")),
        ShadowWelcomeFeature(
          id: "budgets", systemImage: "chart.pie", title: Text("See the month before it ends", tableName: "Onboarding"),
          message: Text("Budgets show your pace, and subscriptions say what is due next.", tableName: "Onboarding")),
        ShadowWelcomeFeature(
          id: "savings", systemImage: "target", title: Text("Save toward something", tableName: "Onboarding"),
          message: Text("What you spend below your usual month fills the goals you name.", tableName: "Onboarding")),
      ],
      note: Text("No account, no ads and no tracking.", tableName: "Onboarding"),
      identifier: OnboardingAccessibilityID.welcomeTitle
    ) {
      actions
    }
  }
}

/// The welcome for a vault this device did not set up, shown once before the app.
struct AccrueReturningWelcome: View {
  let done: () -> Void

  var body: some View {
    AccrueWelcome {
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
    AccrueWelcome {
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
          Text("Restore from an Export…", tableName: "Onboarding").frame(minHeight: ShadowMetrics.tapTarget).contentShape(Rectangle())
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
