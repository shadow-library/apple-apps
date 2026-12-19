import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SettingsView: View {
  let context: AccrueScreenContext
  @State private var model: SettingsModel
  @Environment(\.demoEntry) private var demoEntry

  init(context: AccrueScreenContext) {
    self.context = context
    _model = State(initialValue: SettingsModel(context: context))
  }

  var body: some View {
    List {
      switch model.snapshot.state {
      case .loading:
        Section { ProgressView().frame(maxWidth: .infinity) }
      case .failed(let error):
        Section {
          ShadowCallout(Text("Your settings couldn’t be loaded", tableName: "Settings"), message: error.text, intent: .danger)
            .accessibilityIdentifier(SettingsAccessibilityID.rootLoadFailed)
        }
      case .loaded(let snapshot):
        SettingsMoneySection(model: model, snapshot: snapshot)
      }
      Section {
        AccrueSettingsLinks(store: context.store)
      }
      #if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
        if !context.isDemo { SettingsBankMessageSection() }
      #endif
      if !context.isDemo { SettingsDataSection() }
      if demoEntry != nil { SettingsDemoSection() }
      Section {
        NavigationLink(value: AccrueRoute.settings(.about)) {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("About Shadow Accrue", tableName: "Settings")
            Text("What leaves this device, and the notices of the third-party work Shadow Accrue includes.", tableName: "Settings")
              .shadowFont(.footnote)
              .foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(SettingsAccessibilityID.rootAbout)
      } header: {
        Text("About", tableName: "Settings").foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .navigationTitle(Text(AccrueDestination.settings.title))
    .shadowScreen(.root)
    .task { await model.run() }
  }
}

#if os(iOS) && SHADOW_ACCRUE_BANK_MESSAGES
  private struct SettingsBankMessageSection: View {
    @AppStorage(BankMessagePilot.preference, store: AccrueDeviceDefaults.suite) private var enabled = false

    var body: some View {
      Section {
        Toggle(isOn: $enabled) { Text("Import bank messages", tableName: "Settings") }
          .accessibilityIdentifier(SettingsAccessibilityID.bankMessageToggle)
      } header: {
        Text("Experimental features", tableName: "Settings").foregroundStyle(ShadowColor.textSecondary)
      } footer: {
        Text(
          "Paste a supported bank alert in Expenses to review an expense. Shadow Accrue reads the message on this device and keeps only the expense you save.",
          tableName: "Settings"
        ).listFooter()
      }
    }
  }
#endif

/// The way into the demo while it is not running; the demo itself has no data to export or delete.
private struct SettingsDemoSection: View {
  var body: some View {
    Section {
      Text("See Shadow Accrue at work on sample months, with answers scripted on this device. No key is used, and your own data is not touched.", tableName: "Demo")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
      TryDemoButton().accessibilityIdentifier(SettingsAccessibilityID.rootTryDemo)
    } header: {
      Text("Try the Demo", tableName: "Demo").foregroundStyle(ShadowColor.textSecondary)
    }
  }
}

private struct SettingsMoneySection: View {
  let model: SettingsModel
  let snapshot: SettingsSnapshot

  var body: some View {
    Section {
      if let zone = model.unknownZone { SettingsUnknownZone(identifier: zone) }
      if snapshot == .unreadable {
        ShadowCallout(
          Text("Your money settings couldn’t be read", tableName: "Settings"),
          message: Text("Another device saved them in a form this version can’t read. Update Shadow Accrue to change them here.", tableName: "Settings"),
          intent: .warning
        )
        .accessibilityIdentifier(SettingsAccessibilityID.moneyUnreadable)
      }
      homeCurrency
      if let account = model.account {
        NavigationLink(value: AccrueRoute.settings(.currencies)) {
          LabeledContent {
            Text(verbatim: account.enabledCurrencies.map(\.code).joined(separator: ", "))
          } label: {
            Text("Currencies", tableName: "Settings")
          }
        }
        .accessibilityLabel(Text("Currencies", tableName: "Settings"))
        .accessibilityValue(Text(verbatim: account.enabledCurrencies.map(\.code).joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(SettingsAccessibilityID.moneyCurrencies)
        SettingsFailureRow(error: model.failure(for: .currencies), id: SettingsAccessibilityID.failureCurrencies)
        timeZone(account)
      }
      SettingsRatesRow()
    } header: {
      Text("Money", tableName: "Settings").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text(
        "Your home currency is fixed when you set up, so the totals in your history stay comparable. Spend in another currency keeps its own and converts to this one.",
        tableName: "Settings"
      ).listFooter()
    }
  }

  @ViewBuilder
  private func timeZone(_ account: AccountSettingsRecord) -> some View {
    let zone = Text(verbatim: SettingsCopy.zone(account.timeZone ?? model.deviceZone))
    let help =
      account.timeZone == nil
      ? Text("Not set yet, so your days follow this device’s time zone until you choose one.", tableName: "Settings")
      : Text("Decides which day an expense falls on. Travel does not move it unless you change it here.", tableName: "Settings")
    NavigationLink(value: AccrueRoute.settings(.timeZone)) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        LabeledContent {
          zone
        } label: {
          Text("Your time zone", tableName: "Settings")
        }
        help.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .accessibilityLabel(Text("Your time zone", tableName: "Settings"))
    .accessibilityValue(zone)
    .accessibilityHint(help)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(SettingsAccessibilityID.moneyTimeZone)
    SettingsFailureRow(error: model.failure(for: .timeZone), id: SettingsAccessibilityID.failureTimeZone)
  }

  @ViewBuilder
  private var homeCurrency: some View {
    switch snapshot {
    case .set(let account):
      LabeledContent {
        Text(verbatim: SettingsCurrencies.label(account.defaultCurrency))
      } label: {
        Text("Home currency", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.moneyHomeCurrency)
    case .unset:
      HomeCurrencyPicker(isSaving: model.saving.contains(.homeCurrency)) { code in Task { await model.setHomeCurrency(code) } }
        .accessibilityIdentifier(SettingsAccessibilityID.moneyHomeCurrency)
      SettingsFailureRow(error: model.failure(for: .homeCurrency), id: SettingsAccessibilityID.failureHomeCurrency)
    case .unreadable:
      EmptyView()
    }
  }
}

/// "Fetch exchange rates", for the owner's vault only: the demo has no `AccrueRates`.
private struct SettingsRatesRow: View {
  @Environment(AccrueRates.self) private var rates: AccrueRates?

  var body: some View {
    if let rates {
      Toggle(isOn: Binding(get: { rates.isFetching }, set: { rates.setFetching($0) })) {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text("Fetch exchange rates", tableName: "Settings")
          Text(
            "Asks Frankfurter for the European Central Bank’s daily rate of each currency you spend in, sending only the currencies and the date. A rate you enter on an expense is never replaced. This choice is kept on this device.",
            tableName: "Settings"
          )
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .accessibilityIdentifier(SettingsAccessibilityID.moneyFetchRates)
    }
  }
}

private struct SettingsUnknownZone: View {
  let identifier: String

  var body: some View {
    ShadowCallout(
      Text("This device doesn’t know the time zone \(identifier).", tableName: "Settings"),
      message: Text("Shadow Accrue counts your days in this device’s time zone until its time zone data is updated.", tableName: "Settings"),
      intent: .neutral, systemImage: "globe"
    )
    .accessibilityIdentifier(SettingsAccessibilityID.moneyUnknownZone)
  }
}

/// The home currency of a vault without settings, chosen once.
struct HomeCurrencyPicker: View {
  let isSaving: Bool
  let choose: (CurrencyCode) -> Void

  var body: some View {
    Picker(selection: Binding(get: { CurrencyCode?.none }, set: { code in if let code { choose(code) } })) {
      Text("Choose…", tableName: "Settings").tag(CurrencyCode?.none)
      ForEach(SettingsCurrencies.supported, id: \.self) { code in Text(verbatim: SettingsCurrencies.label(code)).tag(Optional(code)) }
    } label: {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text("Home currency", tableName: "Settings")
        Text("Choose it once to start your budgets. It stays fixed afterwards.", tableName: "Settings")
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .disabled(isSaving)
  }
}

struct SettingsFailureRow: View {
  let error: PresentedError?
  let id: String

  var body: some View {
    if let error { ShadowValidationMessage(error.text, identifier: id) }
  }
}

#Preview {
  if let context = try? AccrueScreenContext.inMemory() {
    NavigationStack {
      SettingsView(context: context)
    }
    .environment(SyncRuntimes(identity: .accrue, factory: nil))
    .environment(AIServices.accrue())
    .environment(SettingsTabs())
    .shadowTheme()
  }
}
