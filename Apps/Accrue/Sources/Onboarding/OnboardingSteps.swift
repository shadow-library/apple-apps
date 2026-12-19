import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct OnboardingBasicsStep: View {
  @Bindable var model: OnboardingModel

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space5) {
      OnboardingLead(
        Text("Shadow Accrue keeps every total in one home currency, and still shows what you spent in any other.", tableName: "Onboarding"))
      OnboardingField(
        label: Text("Home currency", tableName: "Onboarding"),
        helper: Text(
          "Chosen once. Spend in another currency keeps its own and converts to this one, and this stays fixed afterwards.", tableName: "Onboarding")
      ) {
        Picker(selection: $model.draft.currency) {
          ForEach(SettingsCurrencies.supported, id: \.self) { code in Text(verbatim: SettingsCurrencies.label(code)).tag(code) }
        } label: {
          Text("Home currency", tableName: "Onboarding")
        }
        .labelsHidden()
        .accessibilityIdentifier(OnboardingAccessibilityID.basicsHomeCurrency)
      }
      OnboardingField(
        label: Text("Other currencies", tableName: "Onboarding"),
        helper: Text("Offered when you add an expense, beside your home currency. Settings can change them later.", tableName: "Onboarding")
      ) {
        NavigationLink {
          OnboardingCurrencyList(model: model)
        } label: {
          HStack {
            Text(verbatim: otherSummary).foregroundStyle(ShadowColor.textPrimary)
            Spacer()
            Image(systemName: "chevron.forward").foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(OnboardingAccessibilityID.basicsOtherCurrencies)
      }
      OnboardingField(label: Text("Your time zone", tableName: "Onboarding"), helper: zoneHelper) {
        NavigationLink {
          TimeZoneList(selected: model.draft.timeZone, deviceZone: model.deviceZone) { identifier in
            model.draft.timeZone = identifier
            return true
          }
        } label: {
          HStack {
            Text(verbatim: SettingsCopy.zone(model.draft.timeZone)).foregroundStyle(ShadowColor.textPrimary)
            Spacer()
            Image(systemName: "chevron.forward").foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(OnboardingAccessibilityID.basicsTimeZone)
      }
      OnboardingSyncLink()
    }
  }

  private var zoneHelper: Text {
    guard model.draft.timeZone != model.deviceZone else {
      return Text("Detected from this device. It decides which day an expense falls on; travel will not move it unless you change it.", tableName: "Onboarding")
    }
    return Text("This device is set to \(SettingsCopy.zone(model.deviceZone)). Travel will not move your days unless you change it.", tableName: "Onboarding")
  }

  private var otherSummary: String {
    let others = model.draft.enabledCurrencies.dropFirst().map(\.code)
    return others.isEmpty ? String(localized: "None", table: "Onboarding") : others.joined(separator: ", ")
  }
}

/// The currencies offered beside the home currency, which is left out since it is always on.
struct OnboardingCurrencyList: View {
  @Bindable var model: OnboardingModel

  var body: some View {
    List {
      Section {
        ForEach(SettingsCurrencies.supported.filter { $0 != model.draft.currency }, id: \.self) { currency in
          Toggle(
            isOn: Binding(
              get: { model.draft.otherCurrencies.contains(currency) },
              set: { isOn in
                if isOn { model.draft.otherCurrencies.insert(currency) } else { model.draft.otherCurrencies.remove(currency) }
              })
          ) {
            Text(verbatim: SettingsCurrencies.label(currency))
          }
          .accessibilityIdentifier(OnboardingAccessibilityID.currencyOther(currency.code))
        }
      } footer: {
        Text("Spend in another currency keeps its own and converts to your home currency.", tableName: "Onboarding").listFooter()
      }
    }
    .navigationTitle(Text("Currencies", tableName: "Onboarding"))
    .shadowScreen(.pushed)
  }
}

/// Home's monthly limit, which may stay empty: Home then has no limit until one is set in Budgets.
struct OnboardingBudgetStep: View {
  let model: OnboardingModel

  var body: some View {
    let currency = model.draft.currency
    VStack(alignment: .leading, spacing: Spacing.space5) {
      OnboardingLead(
        Text(
          "Home is your monthly budget in \(currency.code). Set a limit for each month now, or leave it empty and set one in Budgets whenever you like.",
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
          Text("Home currency", tableName: "Onboarding"),
          Text("\(draft.currency.code) · fixed from here, so your totals stay comparable", tableName: "Onboarding"), id: OnboardingAccessibilityID.readyHomeCurrency)
        if draft.enabledCurrencies.count > 1 {
          row(
            Text("Other currencies", tableName: "Onboarding"), Text(verbatim: draft.enabledCurrencies.dropFirst().map(\.code).joined(separator: ", ")),
            id: OnboardingAccessibilityID.readyOtherCurrencies)
        }
        row(Text("Your time zone", tableName: "Onboarding"), Text(verbatim: SettingsCopy.zone(draft.timeZone)), id: OnboardingAccessibilityID.readyTimeZone)
        row(Text("Home budget", tableName: "Onboarding"), budget, id: OnboardingAccessibilityID.readyHomeBudget)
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
    guard let limit = model.draft.homeLimitMinor else {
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

/// For a second device: with sync turned on to the same storage, the first device's data arrives and onboarding gives way to it.
struct OnboardingSyncLink: View {
  #if os(macOS)
    @Environment(SettingsTabs.self) private var tabs
    @Environment(\.openSettings) private var openSettings
  #else
    @Environment(SyncRuntimes.self) private var sync
  #endif

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text(
        "Already use Shadow Accrue on another device? Turn on sync with the same storage, and Shadow Accrue opens with your data instead of setting up again.",
        tableName: "Onboarding"
      )
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      #if os(macOS)
        Button {
          tabs.selected = .sync
          tabs.syncKeys = nil
          openSettings()
        } label: {
          label
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(OnboardingAccessibilityID.syncLinkSetUpSync)
      #else
        NavigationLink {
          SyncSettingsView(sync: sync).navigationTitle(Text("Sync", tableName: "Onboarding"))
        } label: {
          label
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(OnboardingAccessibilityID.syncLinkSetUpSync)
      #endif
    }
  }

  private var label: some View {
    Label {
      Text("Set Up Sync", tableName: "Onboarding")
    } icon: {
      Image(systemName: "arrow.triangle.2.circlepath")
    }
  }
}
