import ShadowAppShell
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

/// While the connected storage is read for the first time. What it holds comes in on its own; the owner may go on before that, and nothing is added to it here.
struct OnboardingArrival: View {
  let model: OnboardingModel
  let sync: SyncRuntimes
  let pages: Int
  @State private var sheet: Sheet?
  @State private var attempt = 0

  private struct Sheet: Identifiable {
    let start: SyncKeysStart?

    var id: Bool { start == nil }
  }

  var body: some View {
    page
      .task(id: attempt) { await model.watch() }
      .onChange(of: sync.status) { Task { await model.glance() } }
      .onChange(of: sync.runtime.map(ObjectIdentifier.init)) { Task { await model.look() } }
      .sheet(item: $sheet) {
        attempt += 1
      } content: { sheet in
        SyncSheet(sync: sync, start: sheet.start)
      }
  }

  @ViewBuilder
  private var page: some View {
    switch model.arrival {
    case .looking:
      OnboardingPage(
        systemImage: "arrow.trianglehead.2.clockwise.rotate.90", title: Text("Looking in your storage", tableName: "Onboarding"),
        message: Text("If your workspace is there, it opens here in a moment. A large one can take a few minutes the first time.", tableName: "Onboarding"),
        identifier: OnboardingAccessibilityID.arrivalLooking
      ) {
        VStack(alignment: .leading, spacing: Spacing.space4) {
          ShadowLoading(Text("Reading your storage", tableName: "Onboarding"), extent: .section)
          news
        }
      } actions: {
        otherWays
      }
    case .needsKey:
      OnboardingPage(
        systemImage: "key", title: Text("This device needs a key", tableName: "Onboarding"),
        message: Text(
          "Your workspace is encrypted. Its key comes from your other devices by itself while iCloud Keychain is on, or you can bring it here now.", tableName: "Onboarding"),
        identifier: OnboardingAccessibilityID.arrivalNeedsKey
      ) {
        news
      } actions: {
        Button {
          sheet = Sheet(start: .overview)
        } label: {
          Text("Keys and Devices", tableName: "Onboarding").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowFilled)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(OnboardingAccessibilityID.arrivalKeys)
        otherWays
      }
    case .stuck:
      OnboardingPage(
        systemImage: "exclamationmark.triangle", title: Text("Sync needs your attention", tableName: "Onboarding"),
        message: Text("Something keeps your storage from being read to the end. The sync settings say what it is and how to put it right.", tableName: "Onboarding"),
        identifier: OnboardingAccessibilityID.arrivalStuck
      ) {
        news
      } actions: {
        Button {
          sheet = Sheet(start: nil)
        } label: {
          Text("Sync Settings", tableName: "Onboarding").frame(maxWidth: .infinity)
        }
        .buttonStyle(.shadowFilled)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier(OnboardingAccessibilityID.arrivalSettings)
        otherWays
      }
    }
  }

  @ViewBuilder
  private var news: some View {
    if let failure = model.failure {
      ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: OnboardingAccessibilityID.arrivalFailure) {
        Button {
          attempt += 1
        } label: {
          Text("Try Again", tableName: "Onboarding")
        }
        .accessibilityIdentifier(OnboardingAccessibilityID.arrivalTryAgain)
      }
    }
    if pages > 0 {
      Text("\(pages) pages have arrived so far.", tableName: "Onboarding")
        .shadowFont(.callout)
        .foregroundStyle(ShadowColor.textSecondary)
        .monospacedDigit()
        .accessibilityIdentifier(OnboardingAccessibilityID.arrivalPages)
    }
  }

  /// The ways on that are there whatever the storage says: it can take long, or turn out to be another than the owner meant.
  @ViewBuilder
  private var otherWays: some View {
    Button {
      model.openNow()
    } label: {
      Text("Open Without Waiting", tableName: "Onboarding").frame(maxWidth: .infinity)
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(OnboardingAccessibilityID.arrivalOpenNow)
    Text("What is still on its way appears in your workspace as it arrives.", tableName: "Onboarding")
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
    Button {
      model.backToStorage()
    } label: {
      Text("Back", tableName: "Onboarding").frame(maxWidth: .infinity)
    }
    .buttonStyle(.shadowBordered)
    .disabled(model.isWorking)
    .accessibilityIdentifier(OnboardingAccessibilityID.arrivalBack)
  }
}
