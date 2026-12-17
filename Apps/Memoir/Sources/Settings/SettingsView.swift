import MemoirCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SettingsView: View {
  let context: MemoirScreenContext
  @State private var model: SettingsModel
  @Environment(\.demoEntry) private var demoEntry

  init(context: MemoirScreenContext) {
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
        if model.showsHero { SettingsProfileSection(model: model, snapshot: snapshot) }
        SettingsDaySection(model: model, snapshot: snapshot)
        SettingsMoneySection(model: model, snapshot: snapshot)
      }
      Section {
        MemoirFeaturesLink()
        MemoirSettingsLinks(stores: context.stores)
      }
      #if os(iOS) && SHADOW_MEMOIR_BANK_MESSAGES
        if !context.isDemo { SettingsBankMessageSection() }
      #endif
      if !context.isDemo { SettingsDataSection() }
      if demoEntry != nil { SettingsDemoSection() }
      Section {
        NavigationLink(value: MemoirRoute.settings(.about)) {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("About Memoir", tableName: "Settings")
            Text("What leaves this device, and the notices of the third-party work Memoir includes.", tableName: "Settings")
              .shadowFont(.footnote)
              .foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(SettingsAccessibilityID.rootAbout)
      } header: {
        Text("About", tableName: "Settings")
      }
    }
    .navigationTitle(Text(MemoirDestination.settings.title))
    .shadowScreen(.root)
    .task { await model.run() }
  }
}

#if os(iOS) && SHADOW_MEMOIR_BANK_MESSAGES
  private struct SettingsBankMessageSection: View {
    @AppStorage(BankMessagePilot.preference, store: MemoirDeviceDefaults.suite) private var enabled = false

    var body: some View {
      Section {
        Toggle(isOn: $enabled) { Text("Import bank messages", tableName: "Settings") }
          .accessibilityIdentifier(SettingsAccessibilityID.bankMessageToggle)
      } header: {
        Text("Experimental features", tableName: "Settings")
      } footer: {
        Text(
          "Paste a supported bank alert in Money to review an expense. Memoir reads the message on this device and keeps only the expense you save.",
          tableName: "Settings")
      }
    }
  }
#endif

/// The way into the demo while it is not running; the demo itself has no data to export or delete.
private struct SettingsDemoSection: View {
  var body: some View {
    Section {
      Text("See Memoir at work on a sample week, with answers scripted on this device. No key is used, and your own data is not touched.", tableName: "Demo")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
      TryDemoButton().accessibilityIdentifier(SettingsAccessibilityID.rootTryDemo)
    } header: {
      Text("Try the Demo", tableName: "Demo")
    }
  }
}

private struct SettingsProfileSection: View {
  let model: SettingsModel
  let snapshot: SettingsSnapshot

  var body: some View {
    Section {
      Picker(selection: Binding(get: { snapshot.displayedTitle }, set: { title in Task { await model.displayTitle(title) } })) {
        ForEach(snapshot.earnedTitles) { title in
          Text(verbatim: HeroCatalogue.name(of: title.id)).tag(Optional(title.id))
        }
        Text("No title", tableName: "Settings").tag(TitleID?.none)
      } label: {
        Text("Displayed title", tableName: "Settings")
      }
      .disabled(snapshot.earnedTitles.isEmpty || model.saving.contains(.title))
      .accessibilityIdentifier(SettingsAccessibilityID.profileDisplayedTitle)
      SettingsFailureRow(error: model.failure(for: .title), id: SettingsAccessibilityID.failureTitle)
    } header: {
      Text("Profile", tableName: "Settings")
    } footer: {
      Text("Titles are earned rather than chosen. This picks which earned one is shown.", tableName: "Settings")
    }
  }
}

private struct SettingsDaySection: View {
  let model: SettingsModel
  let snapshot: SettingsSnapshot

  var body: some View {
    Section {
      if let unknown = model.unknownZone {
        SettingsUnknownZone(identifier: unknown.identifier, offset: unknown.fallbackOffsetMinutes)
      }
      if snapshot.account == .unreadable {
        ShadowCallout(
          Text("Your day and money settings couldn’t be read", tableName: "Settings"),
          message: Text("Another device saved them in a form this version can’t read. Update Memoir to change them here.", tableName: "Settings"),
          intent: .warning
        )
        .accessibilityIdentifier(SettingsAccessibilityID.dayUnreadable)
      }
      schedule
      Picker(selection: Binding(get: { WeekStart(stored: model.account?.weekStart ?? 1) }, set: { start in Task { await model.setWeekStart(start) } })) {
        ForEach(WeekStart.allCases, id: \.self) { start in Text(verbatim: SettingsCopy.weekStart(start)).tag(start) }
      } label: {
        Text("Week starts on", tableName: "Settings")
      }
      .disabled(model.account == nil)
      .accessibilityIdentifier(SettingsAccessibilityID.dayWeekStart)
      SettingsFailureRow(error: model.failure(for: .weekStart), id: SettingsAccessibilityID.failureWeekStart)
      timeZone
      if model.showsHero { intensity }
    } header: {
      Text("Day and money", tableName: "Settings")
    } footer: {
      Text("Your wake window decides when a day starts and ends for quests, rather than midnight.", tableName: "Settings")
    }
  }

  @ViewBuilder
  private var schedule: some View {
    let shown = model.shownSchedule ?? ScheduleDraft(wake: ScheduleWindow.standard.start, sleep: ScheduleWindow.standard.end)
    DatePicker(
      selection: Binding(get: { QuestCalendar.time(shown.wake) }, set: { date in Task { await model.setWake(QuestCalendar.minute(of: date)) } }),
      displayedComponents: .hourAndMinute
    ) {
      Text("Wake time", tableName: "Settings")
    }
    .disabled(model.account == nil)
    .accessibilityIdentifier(SettingsAccessibilityID.dayWake)
    DatePicker(
      selection: Binding(get: { QuestCalendar.time(shown.sleep) }, set: { date in Task { await model.setSleep(QuestCalendar.minute(of: date)) } }),
      displayedComponents: .hourAndMinute
    ) {
      Text("Sleep time", tableName: "Settings")
    }
    .disabled(model.account == nil)
    .accessibilityIdentifier(SettingsAccessibilityID.daySleep)
    if let problem = model.scheduleProblem {
      ShadowValidationMessage(Text(verbatim: problem.message), identifier: SettingsAccessibilityID.dayScheduleProblem)
    }
    SettingsFailureRow(error: model.failure(for: .schedule), id: SettingsAccessibilityID.failureSchedule)
  }

  @ViewBuilder
  private var timeZone: some View {
    NavigationLink(value: MemoirRoute.settings(.timeZone)) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        LabeledContent {
          Text(verbatim: SettingsCopy.zone(snapshot.chosenZone ?? model.deviceZone))
        } label: {
          Text("Time Zone", tableName: "Settings")
        }
        zoneHelp.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .accessibilityLabel(Text("Time Zone", tableName: "Settings"))
    .accessibilityValue(Text(verbatim: SettingsCopy.zone(snapshot.chosenZone ?? model.deviceZone)))
    .accessibilityHint(zoneHelp)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier(SettingsAccessibilityID.dayTimeZone)
    SettingsFailureRow(error: model.failure(for: .timeZone), id: SettingsAccessibilityID.failureTimeZone)
  }

  private var zoneHelp: Text {
    if let pending = snapshot.pendingZone, let active = snapshot.zone.inForce {
      return Text(verbatim: SettingsCopy.pending(SettingsCopy.zone(pending), active: SettingsCopy.zone(active)))
    }
    if snapshot.zone.inForce == nil {
      return Text("Not set yet, so your days follow this device’s time zone until you choose one.", tableName: "Settings")
    }
    return Text("Travel does not shift your day unless you change it here.", tableName: "Settings")
  }

  @ViewBuilder
  private var intensity: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Picker(selection: Binding(get: { snapshot.chosenIntensity }, set: { mode in Task { await model.setIntensity(mode) } })) {
        ForEach([IntensityMode.lowIntensity, .standard, .highIntensity], id: \.self) { mode in Text(verbatim: HeroCopy.intensity(mode)).tag(mode) }
      } label: {
        Text("Intensity", tableName: "Settings")
      }
      .disabled(model.saving.contains(.intensity))
      .accessibilityIdentifier(SettingsAccessibilityID.dayIntensity)
      Group {
        if let pending = snapshot.pendingIntensity {
          Text(verbatim: SettingsCopy.pending(HeroCopy.intensity(pending), active: HeroCopy.intensity(snapshot.intensity)))
        } else {
          Text("How much a missed day costs. Lowering it is never punished.", tableName: "Settings")
        }
      }
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
    }
    SettingsFailureRow(error: model.failure(for: .intensity), id: SettingsAccessibilityID.failureIntensity)
  }
}

private struct SettingsMoneySection: View {
  let model: SettingsModel
  let snapshot: SettingsSnapshot

  var body: some View {
    Section {
      homeCurrency
      if let account = model.account {
        if model.showsMoney {
          NavigationLink(value: MemoirRoute.money(.budgets)) {
            VStack(alignment: .leading, spacing: Spacing.space1) {
              Text("Budgets", tableName: "Settings")
              Text("Home’s monthly limit, budgets in other currencies and trips.", tableName: "Settings")
                .shadowFont(.footnote)
                .foregroundStyle(ShadowColor.textSecondary)
            }
          }
          .accessibilityLabel(Text("Budgets", tableName: "Settings"))
          .accessibilityHint(Text("Home’s monthly limit, budgets in other currencies and trips.", tableName: "Settings"))
          .accessibilityAddTraits(.isButton)
          .accessibilityIdentifier(SettingsAccessibilityID.moneyBudgets)
        }
        NavigationLink(value: MemoirRoute.settings(.currencies)) {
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
      }
      SettingsRatesRow()
    } header: {
      Text("Money", tableName: "Settings")
    } footer: {
      Text(
        "Fixed when you set up, so the totals in your history stay comparable. Spend in another currency keeps its own and converts to this one.",
        tableName: "Settings")
    }
  }

  @ViewBuilder
  private var homeCurrency: some View {
    switch snapshot.account {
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

/// "Fetch exchange rates", for the owner's vault only: the demo has no `MemoirRates`.
private struct SettingsRatesRow: View {
  @Environment(MemoirRates.self) private var rates: MemoirRates?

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
  let offset: Int?

  var body: some View {
    ShadowCallout(
      Text("This device doesn’t know the time zone \(identifier).", tableName: "Settings"),
      message: offset.map {
        Text(
          "Memoir keeps counting the account’s days at \(SettingsCopy.offset(minutes: $0)), the last offset recorded for it, until this device’s time zone data is updated.",
          tableName: "Settings")
      } ?? Text("Memoir counts the account’s days in this device’s time zone until its time zone data is updated.", tableName: "Settings"),
      intent: .neutral, systemImage: "globe"
    )
    .accessibilityIdentifier(SettingsAccessibilityID.dayUnknownZone)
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
        Text("Choose it once to set your day and budget. It stays fixed afterwards.", tableName: "Settings")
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
  if let context = try? MemoirScreenContext.inMemory() {
    NavigationStack {
      SettingsView(context: context)
    }
    .environment(SyncRuntimes(identity: .memoir, factory: nil))
    .environment(AIServices.memoir())
    .environment(SettingsTabs())
    .shadowTheme()
  }
}
