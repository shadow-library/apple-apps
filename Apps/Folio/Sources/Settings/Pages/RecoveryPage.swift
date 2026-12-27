import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

/// For when something is wrong: a look through the workspace, the index built again, a backup, and the way back in after every device is lost.
struct RecoveryPage: View {
  @Environment(FolioServices.self) private var services
  @State private var checkup: WorkspaceCheckup?

  var body: some View {
    Form {
      if let checkup {
        CheckSection(checkup: checkup)
        RebuildSection(checkup: checkup)
      }
      RestoreSection()
      if !services.sync.isInert, services.sync.status != .off { PhraseSection() }
    }
    .settingsForm()
    .onAppear { if checkup == nil { checkup = WorkspaceCheckup(workspace: services.workspace) } }
  }
}

private struct CheckSection: View {
  let checkup: WorkspaceCheckup

  var body: some View {
    Section {
      if checkup.work == .checking {
        ShadowLoading(Text("Looking through your workspace", tableName: "Settings"), extent: .inline)
      } else if let failure = checkup.failure {
        SettingsFailure(failure: failure, identifier: SettingsAccessibilityID.recoveryFailure, retryIdentifier: SettingsAccessibilityID.recoveryTryAgain) {
          Task { await checkup.check() }
        }
      } else if let report = checkup.report {
        HealthLines(report: report)
      }
      Button {
        Task { await checkup.check() }
      } label: {
        Text("Check Workspace", tableName: "Settings")
      }
      .disabled(checkup.work != nil)
      .accessibilityIdentifier(SettingsAccessibilityID.recoveryCheck)
    } header: {
      Text("Check", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(Text("Looks for pages that have lost their place, content this version can’t read and missing attachments. Nothing is changed.", tableName: "Settings"))
    }
  }
}

private struct HealthLines: View {
  let report: HealthReport

  var body: some View {
    let findings = HealthFinding.all(in: report)
    if findings.isEmpty {
      Label {
        Text("Everything is in order.", tableName: "Settings")
      } icon: {
        Image(systemName: "checkmark.circle").foregroundStyle(ShadowColor.successText)
      }
      .accessibilityIdentifier(SettingsAccessibilityID.recoveryHealthy)
    } else {
      ForEach(findings, id: \.self) { finding in
        VStack(alignment: .leading, spacing: Spacing.space1) {
          finding.title.foregroundStyle(ShadowColor.textPrimary)
          finding.message.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(SettingsAccessibilityID.finding(finding.key))
      }
    }
  }
}

/// What a check found, one line for each kind of trouble, the ones that can be mended first.
nonisolated enum HealthFinding: Hashable {
  case lost(Int)
  case unreadable(Int)
  case unseenBlocks(Int)
  case looseBlocks(Int)
  case missingFiles(Int, bytes: Int)

  static func all(in report: HealthReport) -> [HealthFinding] {
    let lost = report.orphanedPages + report.orphanedRows + report.loops
    let unreadable = report.unreadable.values.reduce(0, +)
    return [
      lost > 0 ? .lost(lost) : nil, unreadable > 0 ? .unreadable(unreadable) : nil, report.orphanedBlocks > 0 ? .unseenBlocks(report.orphanedBlocks) : nil,
      report.looseBlocks > 0 ? .looseBlocks(report.looseBlocks) : nil,
      report.missingFiles > 0 ? .missingFiles(report.missingFiles, bytes: report.missingBytes) : nil,
    ].compactMap(\.self)
  }

  /// `SettingsAccessibilityID.findingKeys`.
  var key: String {
    switch self {
    case .lost: "lost"
    case .unreadable: "unreadable"
    case .unseenBlocks: "unseen-blocks"
    case .looseBlocks: "loose-blocks"
    case .missingFiles: "missing-files"
    }
  }

  var title: Text {
    switch self {
    case .lost(let count): Text("\(count) pages have lost their place", tableName: "Settings")
    case .unreadable(let count): Text("\(count) items can’t be read", tableName: "Settings")
    case .unseenBlocks(let count): Text("\(count) blocks belong to pages that are gone", tableName: "Settings")
    case .looseBlocks(let count): Text("\(count) blocks have lost their place", tableName: "Settings")
    case .missingFiles(let count, _): Text("\(count) attachments are not on this device", tableName: "Settings")
    }
  }

  var message: Text {
    switch self {
    case .lost: Text("What they were in is gone, so no list shows them. Repair puts them into a new folder.", tableName: "Settings")
    case .unreadable:
      Text("A newer version of Shadow Folio wrote them, or they have only partly arrived. They are kept as they are. Update the app on this device.", tableName: "Settings")
    case .unseenBlocks: Text("Their pages were deleted on another device, or have not arrived yet. They take up little space and do no harm.", tableName: "Settings")
    case .looseBlocks: Text("They are shown at the end of their pages, where you can move them.", tableName: "Settings")
    case .missingFiles(_, let bytes):
      Text(
        "They need \(Int64(bytes).formatted(.byteCount(style: .file))). Sync brings each one when its page shows it, or all of them from Storage & Sync.", tableName: "Settings")
    }
  }
}

private struct RebuildSection: View {
  let checkup: WorkspaceCheckup
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  private var mayMend: Bool { WorkspaceCheckup.mayMend(during: services.sync.status) }

  var body: some View {
    Section {
      if checkup.work == .repairing {
        ShadowLoading(Text("Repairing your workspace", tableName: "Settings"), extent: .inline)
      } else if let repair = checkup.repair {
        outcome(repair)
      }
      Button {
        let title = String(localized: "Recovered Pages", table: "Settings")
        Task { await checkup.mend(folderTitle: title) }
      } label: {
        Text("Repair Workspace", tableName: "Settings")
      }
      .disabled(checkup.work != nil || !mayMend)
      .accessibilityIdentifier(SettingsAccessibilityID.recoveryRepair)
      if !mayMend {
        ShadowValidationMessage(
          Text("Pages may still be on their way from your other devices. Wait until sync is up to date.", tableName: "Settings"), identifier: SettingsAccessibilityID.recoveryWait)
      }
    } header: {
      Text("Repair", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(
        Text(
          "Builds the index of your workspace again, which helps when a list or the search leaves something out, and brings back pages that have lost their place. Nothing you wrote is changed or deleted.",
          tableName: "Settings"))
    }
  }

  @ViewBuilder
  private func outcome(_ repair: RepairReport) -> some View {
    Label {
      if repair.pages > 0 {
        Text("The index is new, and \(repair.pages) pages are back.", tableName: "Settings")
      } else {
        Text("The index is new. No page had lost its place.", tableName: "Settings")
      }
    } icon: {
      Image(systemName: "checkmark.circle").foregroundStyle(ShadowColor.successText)
    }
    .accessibilityIdentifier(SettingsAccessibilityID.recoveryRepaired)
    if let folder = repair.folder {
      Button {
        window.navigator.open(.page(folder))
      } label: {
        Text("Show Recovered Pages", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.recoveryShow)
    }
  }
}

private struct RestoreSection: View {
  @Environment(FolioWindowModel.self) private var window
  @State private var isPicking = false
  @State private var backup: PickedBackup?

  var body: some View {
    Section {
      Button {
        isPicking = true
      } label: {
        Text("Restore a Backup…", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.recoveryRestore)
      SettingsPageLink(page: .backups)
    } header: {
      Text("Go back", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(Text("A backup comes in as a copy beside what you have now, and replaces nothing.", tableName: "Settings"))
    }
    .picksBackup(isPresented: $isPicking) {
      backup = $0
    } onFailure: {
      window.failure = $0
    }
    .restoresBackup($backup)
  }
}

private struct PhraseSection: View {
  @Environment(FolioServices.self) private var services
  @Environment(SettingsTabs.self) private var tabs
  @State private var isShowingKeys = false

  var body: some View {
    Section {
      Button {
        #if os(macOS)
          tabs.syncKeys = .overview
          tabs.selected = .sync
        #else
          isShowingKeys = true
        #endif
      } label: {
        Text("Recovery Phrase and Keys…", tableName: "Settings")
      }
      .accessibilityIdentifier(SettingsAccessibilityID.recoveryPhrase)
    } header: {
      Text("If you lose your devices", tableName: "Settings")
    } footer: {
      ShadowSectionFooter(
        Text("With a recovery phrase you can open the copy in your storage on a new device. Without one, only a device that still has the workspace can.", tableName: "Settings"))
    }
    .sheet(isPresented: $isShowingKeys) { SyncSheet(sync: services.sync, start: .overview) }
  }
}
