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
            prompt: Text(verbatim: MoneyText.limitExample(model.draft.format)).shadowPrompt()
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
      ViewThatFits(in: .horizontal) {
        summary(draft, isStacked: false)
        summary(draft, isStacked: true)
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

  /// Every row in one layout, so the values share a column or all stand under their terms.
  private func summary(_ draft: OnboardingDraft, isStacked: Bool) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      row(
        Text("Currency", tableName: "Onboarding"), Text(verbatim: SettingsCurrencies.label(draft.currency)), isStacked: isStacked,
        id: OnboardingAccessibilityID.readyCurrency)
      row(Text("Monthly budget", tableName: "Onboarding"), budget, isStacked: isStacked, id: OnboardingAccessibilityID.readyBudget)
    }
  }

  private func row(_ term: Text, _ value: Text, isStacked: Bool, id: String) -> some View {
    let layout =
      isStacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.space3))
    return layout {
      term.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).frame(width: isStacked ? nil : termWidth, alignment: .leading)
      value.shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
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
  @ScaledMetric(relativeTo: .headline) private var symbolWidth: CGFloat = 28

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      devices
      point(
        "iphone.and.arrow.forward", Text("Already use Shadow Accrue?", tableName: "Onboarding"),
        Text("Choose the same storage as your other device, and your data opens here.", tableName: "Onboarding"))
      point(
        "lock", Text("Private and optional", tableName: "Onboarding"),
        Text("Your data is encrypted before it leaves this device.", tableName: "Onboarding"))
      status
    }
  }

  private var devices: some View {
    HStack(spacing: Spacing.space4) {
      Image(systemName: "iphone").shadowFont(.largeTitle)
      Image(systemName: "arrow.triangle.2.circlepath").shadowFont(.title2)
      Image(systemName: "laptopcomputer").shadowFont(.largeTitle)
    }
    .foregroundStyle(ShadowColor.accentText)
    .padding(.vertical, Spacing.space6)
    .frame(maxWidth: .infinity)
    .background(ShadowColor.accentSoft, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
    .accessibilityHidden(true)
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

  private func point(_ systemImage: String, _ title: Text, _ message: Text) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
      Image(systemName: systemImage).shadowFont(.headline).foregroundStyle(ShadowColor.accentText).frame(width: symbolWidth).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        message.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

struct OnboardingSyncButton: View {
  let isSyncOn: Bool
  #if os(macOS)
    @Environment(SettingsTabs.self) private var tabs
    @Environment(\.openSettings) private var openSettings
  #else
    @Environment(SyncRuntimes.self) private var sync
  #endif

  var body: some View {
    link
      .buttonStyle(isSyncOn ? .shadowBordered : .shadowFilled)
      .accessibilityIdentifier(OnboardingAccessibilityID.syncSetUp)
  }

  @ViewBuilder
  private var link: some View {
    #if os(macOS)
      Button {
        tabs.selected = .sync
        tabs.syncKeys = nil
        openSettings()
      } label: {
        title
      }
    #else
      NavigationLink {
        SyncSettingsView(sync: sync, opensChoices: true).navigationTitle(Text("Sync", tableName: "Onboarding"))
      } label: {
        title.frame(maxWidth: .infinity)
      }
      .controlSize(.large)
    #endif
  }

  private var title: Text {
    isSyncOn ? Text("Open Sync", tableName: "Onboarding") : Text("Set Up Sync", tableName: "Onboarding")
  }
}
