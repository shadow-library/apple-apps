import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Backups, moving pages in and out, how long things are kept, and what the workspace holds.
struct DataPage: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(WorkspaceDeletion.self) private var deletion: WorkspaceDeletion?

  var body: some View {
    Form {
      Section {
        SettingsPageLink(page: .backups)
        Button {
          window.navigator.sheet = .importFiles([])
        } label: {
          Label(title: { Text("Import…", tableName: "Settings") }, icon: { Image(systemName: "square.and.arrow.down") })
        }
        .accessibilityIdentifier(SettingsAccessibilityID.dataImport)
        Button {
          window.navigator.sheet = .export(.workspace)
        } label: {
          Label(title: { Text("Export…", tableName: "Settings") }, icon: { Image(systemName: "square.and.arrow.up") })
        }
        .accessibilityIdentifier(SettingsAccessibilityID.dataExport)
      } footer: {
        ShadowSectionFooter(Text("Export saves your whole workspace as Markdown, HTML, PDF or a backup.", tableName: "Settings"))
      }
      if let settings = services.library.settings { TrashSection(days: settings.trashDays) }
      Section {
        Text("Shadow Folio keeps a version of a page before it changes: all from the last day, then the newest of each day for a month, then of each week.", tableName: "Settings")
          .accessibilityIdentifier(SettingsAccessibilityID.dataVersions)
      } header: {
        Text("Older versions", tableName: "Settings")
      } footer: {
        ShadowSectionFooter(Text("A page keeps up to 100 of them. Versions you name are kept until you delete them.", tableName: "Settings"))
      }
      UsageSection()
      if deletion?.isOffered == true {
        Section {
          NavigationLink(value: FolioPlace.settingsPage(.delete)) {
            Label {
              Text(SettingsPage.delete.title)
            } icon: {
              Image(systemName: SettingsPage.delete.systemImage)
            }
            .foregroundStyle(ShadowColor.destructiveLabel)
          }
          .accessibilityIdentifier(SettingsAccessibilityID.link(SettingsPage.delete.rawValue))
        } footer: {
          ShadowSectionFooter(Text("Deletes everything on this device and begins again.", tableName: "Settings"))
        }
      }
    }
    .settingsForm()
  }
}

/// How long the trash keeps things. A shorter time takes some that wait there already, so the owner hears how many before it counts.
private struct TrashSection: View {
  struct Change: Equatable {
    let days: Int
    let reach: TrashReach
  }

  let days: Int
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @State private var change: Change?

  var body: some View {
    Section {
      Picker(selection: Binding(get: { days }, set: { choose($0) })) {
        ForEach(choices, id: \.self) { days in name(days).tag(days) }
      } label: {
        Text("Delete Pages in the Trash", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.dataTrash)
    } header: {
      Text("Trash", tableName: "Settings")
    } footer: {
      if days > 0 {
        ShadowSectionFooter(
          Text(
            "It can take longer, since a device first makes sure of the date and of what your others changed. This is the same on all your devices.", tableName: "Settings"))
      } else {
        ShadowSectionFooter(Text("This is the same on all your devices.", tableName: "Settings"))
      }
    }
    .shadowAlert(
      Text("Delete pages from the trash sooner?", tableName: "Settings"), isPresented: Binding(get: { change != nil }, set: { if !$0 { change = nil } }),
      presenting: change
    ) { change in
      Button(role: .destructive) {
        save(change.days)
      } label: {
        Text("Delete After \(change.days) Days", tableName: "Settings")
      }
      .shadowDestructiveDialogAction()
      .accessibilityIdentifier(SettingsAccessibilityID.dataTrashSooner)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Settings")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(SettingsAccessibilityID.dataTrashCancel)
    } message: { change in
      Text(verbatim: SettingsWords.goingSooner(change.reach))
    }
  }

  /// A newer version may have stored a time that is not offered here.
  private var choices: [Int] {
    let offered = SettingsRecord.trashDayChoices
    return offered.contains(days) ? offered : [days] + offered
  }

  private func name(_ days: Int) -> Text {
    days == 0 ? Text("Never", tableName: "Settings") : Text("After \(days) Days", tableName: "Settings")
  }

  private func choose(_ chosen: Int) {
    guard chosen != days else { return }
    let workspace = services.workspace
    window.perform {
      let moment = workspace.moment()
      let reach = days == 0 || chosen < days ? try await workspace.read { reads in try TrashReach.load(days: chosen, at: moment, in: reads) } : nil
      if let reach, !reach.isEmpty { change = Change(days: chosen, reach: reach) } else { save(chosen) }
    }
  }

  private func save(_ days: Int) {
    let workspace = services.workspace
    window.perform { try await WorkspaceSettings(workspace).update { $0.trashDays = days } }
  }
}

private struct UsageSection: View {
  @Environment(FolioServices.self) private var services
  @State private var reader = ReadObserver<WorkspaceStatistics>()
  @State private var attempt = 0

  var body: some View {
    Section {
      switch reader.state {
      case .loading: ShadowLoading(Text("Counting", tableName: "Settings"), extent: .section)
      case .failed(let failure):
        SettingsFailure(failure: failure, identifier: SettingsAccessibilityID.dataUsageFailure, retryIdentifier: SettingsAccessibilityID.dataUsageTryAgain) { attempt += 1 }
      case .loaded(let statistics):
        count(statistics.pages, Text("Pages", tableName: "Settings"))
        count(statistics.folders, Text("Folders", tableName: "Settings"))
        count(statistics.databases, Text("Databases", tableName: "Settings"))
        count(statistics.rows, Text("Rows", tableName: "Settings"))
        count(statistics.tags, Text("Tags", tableName: "Settings"))
        count(statistics.trashed, Text("In the trash", tableName: "Settings"))
        LabeledContent {
          Text(verbatim: "\(statistics.attachments.formatted()) · \(statistics.attachmentBytes.formatted(.byteCount(style: .file)))")
        } label: {
          Text("Attachments", tableName: "Settings")
        }
        .accessibilityIdentifier(SettingsAccessibilityID.dataUsageAttachments)
      }
    } header: {
      Text("What it holds", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(Text("An attachment counts once, however many pages show it.", tableName: "Settings"))
    }
    .task(id: attempt) {
      let workspace = services.workspace
      await reader.run { workspace.observe(WorkspaceStatistics.kinds) { try WorkspaceStatistics.load(in: $0) } }
    }
  }

  private func count(_ number: Int, _ label: Text) -> some View {
    LabeledContent {
      Text(number, format: .number)
    } label: {
      label
    }
  }
}
