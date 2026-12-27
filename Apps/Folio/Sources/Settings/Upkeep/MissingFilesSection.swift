import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import ShadowSyncRuntime
import SwiftUI

/// What Shadow Folio adds to the sync settings: attachments that came by name only, and their download.
struct MissingFilesSection: View {
  let services: FolioServices
  @State private var isLooking = false

  private var downloads: FileDownloads { services.downloads }

  var body: some View {
    if services.sync.status != .off || downloads.isRunning || downloads.missing?.isEmpty == false {
      ShadowGroupedSection {
        content
          .padding(Spacing.space3)
          .frame(maxWidth: .infinity, alignment: .leading)
      } header: {
        ShadowSectionHeader(Text("Attachments", tableName: "Settings"))
      } footer: {
        ShadowSectionFooter(
          Text("Pictures and files come to this device when a page first shows them. Download them all to have them without a connection.", tableName: "Settings"))
      }
      .task(id: services.sync.status) {
        isLooking = true
        await downloads.look()
        isLooking = false
      }
    }
  }

  @ViewBuilder
  private var content: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      if let progress = downloads.progress {
        running(progress)
      } else if let missing = downloads.missing {
        waiting(missing)
      } else if let failure = downloads.failure {
        SettingsFailure(failure: failure, identifier: SettingsAccessibilityID.filesFailure, retryIdentifier: SettingsAccessibilityID.filesTryAgain) {
          Task { await downloads.look() }
        }
      } else if isLooking {
        ShadowLoading(Text("Looking for attachments", tableName: "Settings"), extent: .inline)
      }
      if let problem = downloads.problem, !downloads.isRunning { message(problem) }
    }
  }

  private func running(_ progress: FileDownloads.Progress) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      ProgressView(value: progress.fraction) {
        Text("\(progress.done) of \(progress.total) downloaded", tableName: "Settings").monospacedDigit()
      }
      .progressViewStyle(.shadowLinear)
      .accessibilityIdentifier(SettingsAccessibilityID.filesProgress)
      Button {
        downloads.stop()
      } label: {
        Text("Stop Downloading", tableName: "Settings")
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(SettingsAccessibilityID.filesStop)
    }
  }

  @ViewBuilder
  private func waiting(_ missing: [FileReference]) -> some View {
    if missing.isEmpty {
      Label {
        Text("Every attachment is on this device.", tableName: "Settings")
      } icon: {
        Image(systemName: "checkmark.circle").foregroundStyle(ShadowColor.successText)
      }
      .accessibilityIdentifier(SettingsAccessibilityID.filesComplete)
    } else {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        Text("\(missing.count) attachments are not on this device", tableName: "Settings")
        Text(Int64(downloads.missingBytes), format: .byteCount(style: .file)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(SettingsAccessibilityID.filesMissing)
      Button {
        downloads.start()
      } label: {
        Text("Download All", tableName: "Settings")
      }
      .buttonStyle(.shadowBordered)
      .disabled(services.sync.status == .off)
      .accessibilityIdentifier(SettingsAccessibilityID.filesDownload)
    }
  }

  @ViewBuilder
  private func message(_ problem: FileDownloads.Problem) -> some View {
    switch problem {
    case .unreachable:
      ShadowValidationMessage(
        Text("Your storage can’t be reached now. Try again once sync is up to date.", tableName: "Settings"), identifier: SettingsAccessibilityID.filesProblem)
    case .absent(let count):
      ShadowValidationMessage(
        Text("\(count) attachments are not in your storage yet. The device that added them has to sync first.", tableName: "Settings"),
        identifier: SettingsAccessibilityID.filesProblem)
    case .failed(let failure):
      ShadowValidationMessage(Text("Some attachments could not be downloaded. \(failure.headline)", tableName: "Settings"), identifier: SettingsAccessibilityID.filesProblem)
    }
  }
}
