import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct OnboardingBasicsStep: View {
  @Bindable var model: OnboardingModel

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      OnboardingLead(
        Text("Each budget is in one currency, the one your bank account is in. Start with the account you use most.", tableName: "Onboarding"))
      OnboardingField(
        label: Text("Currency", tableName: "Onboarding"),
        helper: Text(
          "Have accounts in other currencies? Add a budget for each in Budgets, any time.", tableName: "Onboarding")
      ) {
        Picker(selection: $model.draft.currency) {
          ForEach(SettingsCurrencies.supported, id: \.self) { code in Text(verbatim: SettingsCurrencies.label(code)).tag(code) }
        } label: {
          Text("Currency", tableName: "Onboarding")
        }
        .labelsHidden()
        .accessibilityIdentifier(OnboardingAccessibilityID.basicsCurrency)
      }
    }
  }
}

/// The first budget's monthly limit, which may stay empty: the budget then has no limit until one is set in Budgets.
struct OnboardingBudgetStep: View {
  let model: OnboardingModel

  var body: some View {
    let currency = model.draft.currency
    VStack(alignment: .leading, spacing: Spacing.space5) {
      OnboardingLead(
        Text(
          "This is your monthly budget in \(currency.code). Set a limit now, or leave it empty and set one in Budgets whenever you like.",
          tableName: "Onboarding"))
      OnboardingField(
        label: Text("Monthly limit", tableName: "Onboarding"),
        helper: Text("Lowering the limit applies to this month at once; raising it waits for the next month.", tableName: "Onboarding"),
        problem: model.shownProblem.map { OnboardingCopy.problem($0, in: model.draft) }, problemID: OnboardingAccessibilityID.budgetProblem
      ) {
        HStack(spacing: Spacing.space2) {
          TextField(
            text: Binding(get: { model.draft.budgetText }, set: { model.setBudgetText($0) }),
            prompt: Text(verbatim: MoneyText.example(currency, format: model.draft.format))
          ) {
            Text("Monthly limit", tableName: "Onboarding")
          }
          .shadowField(identifier: OnboardingAccessibilityID.budgetLimit)
          .monospacedDigit()
          .autocorrectionDisabled()
          #if os(iOS)
            .keyboardType(.decimalPad)
          #endif
          .accessibilityHint(Text(verbatim: currency.code))
          .onSubmit { model.advance() }
          Text(verbatim: currency.code).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
        }
      }
    }
  }
}

struct OnboardingReadyStep: View {
  let model: OnboardingModel
  @Environment(\.locale) private var locale
  @ScaledMetric(relativeTo: .subheadline) private var termWidth: CGFloat = 150

  var body: some View {
    let draft = model.draft
    VStack(alignment: .leading, spacing: Spacing.space4) {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        row(
          Text("Currency", tableName: "Onboarding"),
          Text(verbatim: SettingsCurrencies.label(draft.currency)), id: OnboardingAccessibilityID.readyCurrency)
        row(Text("Monthly budget", tableName: "Onboarding"), budget, id: OnboardingAccessibilityID.readyBudget)
      }
      Text("Subscriptions, trips, savings goals and receipts are all there whenever you first reach for them.", tableName: "Onboarding")
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
      if let failure = model.failure {
        ShadowCallout(
          Text("Setup wasn’t saved", tableName: "Onboarding"),
          message: Text(
            verbatim: [failure.headline, String(localized: "Nothing was changed. Go back to check the details, then create it again.", table: "Onboarding")]
              .joined(separator: "\n")),
          intent: .danger
        ) {
          Button {
            Task { await model.finish() }
          } label: {
            Text("Try Again", tableName: "Onboarding")
          }
          .disabled(model.isSaving)
          .accessibilityIdentifier(OnboardingAccessibilityID.readyRetry)
        }
        .accessibilityIdentifier(OnboardingAccessibilityID.readyFailure)
      }
    }
  }

  private var budget: Text {
    guard let limit = model.draft.limitMinor else {
      return Text("No limit yet · set one in Budgets whenever you like", tableName: "Onboarding")
    }
    return Text("\(MoneyText.formatted(limit, model.draft.currency, locale: locale)) a month", tableName: "Onboarding")
  }

  private func row(_ term: Text, _ value: Text, id: String) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
        term.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).frame(width: termWidth, alignment: .leading)
        value.shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
      }
      VStack(alignment: .leading, spacing: Spacing.space1) {
        term.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        value.shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(id)
  }
}

struct OnboardingLead: View {
  let text: Text

  init(_ text: Text) {
    self.text = text
  }

  var body: some View {
    text.shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).fixedSize(horizontal: false, vertical: true)
  }
}

/// With sync turned on to the storage another device uses, that device's data arrives and onboarding gives way to it.
struct OnboardingSyncStep: View {
  let model: OnboardingModel
  #if os(macOS)
    @Environment(SettingsTabs.self) private var tabs
    @Environment(\.openSettings) private var openSettings
  #else
    @Environment(SyncRuntimes.self) private var sync
  #endif

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      point(
        "iphone.and.arrow.forward", Text("Already use Shadow Accrue on another device?", tableName: "Onboarding"),
        Text("Turn on sync with the same storage. Your data opens here, with nothing to set up again.", tableName: "Onboarding"))
      point(
        "sparkles", Text("New to Shadow Accrue?", tableName: "Onboarding"),
        Text("Sync keeps your devices up to date. It’s optional, and your data is encrypted before it leaves this device.", tableName: "Onboarding"))
      status
      setUp
    }
  }

  @ViewBuilder
  private var status: some View {
    if let hold = model.syncHold {
      OnboardingSyncHoldNotice(hold: hold)
    } else if model.syncNeedsAttention {
      ShadowCallout(
        Text("Sync needs your attention", tableName: "Onboarding"), message: Text("Open Sync to see why.", tableName: "Onboarding"), intent: .warning,
        identifier: OnboardingAccessibilityID.syncAttention)
    } else if model.isSyncOn {
      ShadowCallout(
        Text("Sync is on", tableName: "Onboarding"),
        message: Text("There’s nothing from another device yet, so continue to set up your first budget.", tableName: "Onboarding"), intent: .success,
        identifier: OnboardingAccessibilityID.syncOn)
    }
  }

  @ViewBuilder
  private var setUp: some View {
    #if os(macOS)
      Button {
        tabs.selected = .sync
        tabs.syncKeys = nil
        openSettings()
      } label: {
        label
      }
      .buttonStyle(model.isSyncOn ? .shadowBordered : .shadowFilled)
      .accessibilityIdentifier(OnboardingAccessibilityID.syncSetUp)
    #else
      NavigationLink {
        SyncSettingsView(sync: sync).navigationTitle(Text("Sync", tableName: "Onboarding"))
      } label: {
        label
      }
      .buttonStyle(model.isSyncOn ? .shadowBordered : .shadowFilled)
      .accessibilityIdentifier(OnboardingAccessibilityID.syncSetUp)
    #endif
  }

  private var label: some View {
    Label {
      model.isSyncOn ? Text("Open Sync", tableName: "Onboarding") : Text("Set Up Sync", tableName: "Onboarding")
    } icon: {
      Image(systemName: "arrow.triangle.2.circlepath")
    }
  }

  private func point(_ systemImage: String, _ title: Text, _ message: Text) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
      Image(systemName: systemImage).foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        message.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}
