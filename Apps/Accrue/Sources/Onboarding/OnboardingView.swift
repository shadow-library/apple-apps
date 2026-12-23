import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

struct OnboardingView: View {
  @State private var model: OnboardingModel
  @State private var restore: RestoreModel
  @Environment(SyncRuntimes.self) private var sync: SyncRuntimes?

  init(context: AccrueScreenContext) {
    _model = State(initialValue: OnboardingModel(context: context))
    _restore = State(initialValue: RestoreModel(context: context))
  }

  var body: some View {
    Group {
      if model.isWelcoming {
        OnboardingWelcome(model: model, restore: restore)
      } else {
        steps
      }
    }
    .onChange(of: sync?.status, initial: true) { _, status in model.syncStatus = status ?? .off }
    .task(id: RestoreSyncKey(status: sync?.status, hasStarted: sync?.hasStarted == true)) {
      let sync = sync
      restore.syncSettled = { await RestoreModel.settled(sync) }
      await restore.refresh()
    }
    .restoreArchivePicker(restore)
    .sheet(isPresented: Binding(get: { restore.isPresentingConfirmation }, set: { if !$0 { restore.cancel() } })) {
      RestoreConfirmation(model: restore)
    }
  }

  private var steps: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.space5) {
          header
          ShadowCard {
            step.frame(maxWidth: .infinity, alignment: .leading)
          }
          footer
        }
        .padding(Spacing.space4)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
      }
      .scrollDismissesKeyboard(.immediately)
      .background(ShadowColor.surfaceApp)
      .navigationTitle(Text("Set Up", tableName: "Onboarding"))
      .shadowScreen(.root)
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ShadowSteps(
        current: OnboardingStep.allCases.firstIndex(of: model.step) ?? 0, titles: OnboardingStep.allCases.map { Text(verbatim: OnboardingCopy.title($0)) },
        position: { position in Text("Step \(position.number) of \(position.count)", tableName: "Onboarding") }
      )
      .accessibilityIdentifier(OnboardingAccessibilityID.headerSteps)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text(verbatim: OnboardingCopy.title(model.step)).shadowFont(.title2).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier(OnboardingAccessibilityID.headerTitle)
        Text(verbatim: OnboardingCopy.subtitle(model.step)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }

  @ViewBuilder
  private var step: some View {
    switch model.step {
    case .sync: OnboardingSyncStep(model: model)
    case .basics: OnboardingBasicsStep(model: model)
    case .budget: OnboardingBudgetStep(model: model)
    case .ready: OnboardingReadyStep(model: model)
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if model.step == .ready, let hold = model.syncHold { OnboardingSyncHoldNotice(hold: hold) }
      #if !os(macOS)
        if model.step == .sync { OnboardingSyncButton(isSyncOn: model.isSyncOn) }
      #endif
      HStack(spacing: Spacing.space3) {
        Button {
          model.back()
        } label: {
          Text("Back", tableName: "Onboarding")
        }
        .accessibilityIdentifier(OnboardingAccessibilityID.footerBack)
        .buttonStyle(.shadowBordered)
        .disabled(model.isSaving)
        if !continueFillsRow { Spacer() }
        if model.step == .ready {
          Button {
            Task { await model.finish() }
          } label: {
            Text("Start Using Shadow Accrue", tableName: "Onboarding")
          }
          .buttonStyle(.shadowFilled)
          .shadowLoading(model.isSaving)
          .disabled(model.isSaving || model.syncHold != nil)
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier(OnboardingAccessibilityID.footerCreate)
        } else {
          Button {
            model.advance()
          } label: {
            continueLabel.frame(maxWidth: continueFillsRow ? .infinity : nil)
          }
          .buttonStyle(isSyncOffered ? .shadowBordered : .shadowFilled)
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier(OnboardingAccessibilityID.footerContinue)
          #if os(macOS)
            if model.step == .sync { OnboardingSyncButton(isSyncOn: model.isSyncOn) }
          #endif
        }
      }
      Text(verbatim: OnboardingCopy.footNote(model.step))
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(OnboardingAccessibilityID.footerNote)
    }
  }

  private var isSyncOffered: Bool { model.step == .sync && !model.isSyncOn }

  private var continueFillsRow: Bool {
    #if os(macOS)
      false
    #else
      isSyncOffered
    #endif
  }

  private var continueLabel: Text {
    switch model.next {
    case .ready: Text("Review", tableName: "Onboarding")
    case .basics where !model.isSyncOn: Text("Continue Without Sync", tableName: "Onboarding")
    default: Text("Continue", tableName: "Onboarding")
    }
  }
}

/// Why "Start Using Shadow Accrue" waits: sync is bringing another device's data, which onboarding would otherwise overwrite.
struct OnboardingSyncHoldNotice: View {
  let hold: OnboardingSyncHold

  var body: some View {
    switch hold {
    case .arriving:
      ShadowCallout(
        Text("Your other device’s data is still arriving", tableName: "Onboarding"),
        message: Text(
          "Shadow Accrue opens with it as soon as sync finishes, so there may be nothing to set up here. Wait a moment before creating anything.", tableName: "Onboarding"),
        intent: .info, systemImage: "arrow.triangle.2.circlepath"
      )
      .accessibilityIdentifier(OnboardingAccessibilityID.syncHoldArriving)
    case .awaitingKey:
      ShadowCallout(
        Text("This device is waiting for your data’s key", tableName: "Onboarding"),
        message: Text("Your other device’s data is still arriving. Finish adding this device in Sync, and Shadow Accrue opens with your data instead.", tableName: "Onboarding"),
        intent: .warning, systemImage: "key"
      )
      .accessibilityIdentifier(OnboardingAccessibilityID.syncHoldAwaitingKey)
    }
  }
}

private struct RestoreSyncKey: Equatable {
  let status: SyncStatus?
  let hasStarted: Bool
}

/// A labelled field with its helper and, once touched, its problem.
struct OnboardingField<Content: View>: View {
  let label: Text
  var helper: Text?
  var problem: String?
  var problemID: String?
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      label.shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      content
      if let problem {
        ShadowValidationMessage(Text(verbatim: problem), identifier: problemID ?? OnboardingAccessibilityID.fieldProblem)
      } else if let helper {
        helper.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }
}

#Preview {
  if let context = try? AccrueScreenContext.inMemory() {
    OnboardingView(context: context)
      .environment(SyncRuntimes(identity: .accrue, factory: nil))
      .environment(SettingsTabs())
      .shadowTheme()
  }
}
