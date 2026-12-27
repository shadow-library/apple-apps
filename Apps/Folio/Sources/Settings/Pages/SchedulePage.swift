import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Every template that makes pages by itself, when it does next, and how the work the app does by itself went.
struct SchedulePage: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @State private var reader = ReadObserver<RecurringPages>()
  @State private var attempt = 0

  private struct Reading: Hashable {
    let today: CivilDate
    let attempt: Int
  }

  var body: some View {
    let today = services.day.today
    Form {
      switch reader.state {
      case .loading: Section { ShadowLoading(Text("Reading your templates", tableName: "Settings"), extent: .section) }
      case .failed(let failure):
        Section {
          SettingsFailure(failure: failure, identifier: SettingsAccessibilityID.scheduleFailure, retryIdentifier: SettingsAccessibilityID.scheduleTryAgain) { attempt += 1 }
        }
      case .loaded(let recurring) where recurring.items.isEmpty:
        Section {
          Text("No template repeats. Open one and choose when it should make a page by itself, such as a journal page every morning.", tableName: "Settings")
            .foregroundStyle(ShadowColor.textSecondary)
            .accessibilityIdentifier(SettingsAccessibilityID.scheduleEmpty)
        }
      case .loaded(let recurring):
        Section {
          ForEach(recurring.items) { item in row(item, today: today) }
        } footer: {
          ShadowSectionFooter(Text("Pages are made when Shadow Folio is open. After days it was closed, each template makes the last page that was due.", tableName: "Settings"))
        }
      }
      UpkeepSection(status: services.upkeep.status) { services.upkeep.runIfDue() }
    }
    .settingsForm()
    .task(id: Reading(today: today, attempt: attempt)) {
      let workspace = services.workspace
      await reader.run { workspace.observe([.template, .page]) { try RecurringPages.load(on: today, in: $0) } }
    }
  }

  private func row(_ item: RecurringPages.Item, today: CivilDate) -> some View {
    Button {
      window.navigator.push(.template(item.id))
    } label: {
      HStack(spacing: Spacing.space3) {
        PageIconView(icon: item.template.icon, variant: item.template.variant?.pageVariant ?? .page, side: Spacing.space6)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text(verbatim: TemplateWords.name(item.template.name)).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: RepeatingWords.line(item, today: today)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        Spacer(minLength: 0)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(SettingsAccessibilityID.schedule(item.id.text))
  }
}

/// What the app does by itself about the workspace: making pages, emptying the trash, thinning versions, letting go of files nothing shows.
private struct UpkeepSection: View {
  let status: UpkeepStatus
  let run: () -> Void

  var body: some View {
    Section {
      if status.isRunning {
        ShadowLoading(Text("Working", tableName: "Settings"), extent: .inline)
      } else if let last = status.lastRun {
        LabeledContent {
          Text(last, format: .dateTime.day().month().hour().minute())
        } label: {
          Text("Last done", tableName: "Settings")
        }
        .accessibilityIdentifier(SettingsAccessibilityID.scheduleLast)
      }
      if !status.isRunning, !status.failures.isEmpty {
        ShadowCallout(
          Text("Some of it could not be done", tableName: "Settings"), message: Text(verbatim: UpkeepWords.line(status.failures)), intent: .warning,
          identifier: SettingsAccessibilityID.scheduleProblem
        ) {
          Button(action: run) { Text("Try Again", tableName: "Settings") }
            .accessibilityIdentifier(SettingsAccessibilityID.scheduleRun)
        }
      }
    } header: {
      Text("Done by itself", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(
        Text(
          "Each hour while it is open, Shadow Folio makes the pages that are due, deletes what has been in the trash too long and thins out old versions.", tableName: "Settings"))
    }
  }
}

nonisolated enum UpkeepWords {
  /// What failed, in a fixed order, with the codes for whoever is asked about them.
  static func line(_ failures: [UpkeepStep.Name: String]) -> String {
    let named = failures.map { (name($0.key), $0.value) }.sorted { $0.0 < $1.0 }
    return named.map { "\($0.0) (\($0.1))" }.formatted(.list(type: .and))
  }

  static func name(_ step: UpkeepStep.Name) -> String {
    switch step {
    case .recurring: String(localized: "Making pages from templates", table: "Settings")
    case .trash: String(localized: "Emptying the trash", table: "Settings")
    case .versions: String(localized: "Thinning out old versions", table: "Settings")
    case .attachments: String(localized: "Removing unused files", table: "Settings")
    case .conflicts: String(localized: "Keeping both sides of a conflict", table: "Settings")
    default: String(localized: "Other upkeep", table: "Settings")
    }
  }
}
