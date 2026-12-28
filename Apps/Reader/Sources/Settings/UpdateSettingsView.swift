import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

struct UpdateSettingsView: View {
  @Bindable var model: SettingsModel
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if case .failed(let error) = model.settings.state {
          ShadowCallout(
            Text("Your settings couldn’t be read", tableName: "Settings"), message: error.text, intent: .danger, identifier: SettingsAccessibilityID.updatesFailed)
        }
        checking
        downloading
        followed
      }
      .padding(.horizontal, Spacing.space4)
      .padding(.top, Spacing.space4)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Updates", tableName: "Settings"))
    .shadowScreen(.pushed)
    .task(id: scenePhase) { await model.readNotificationPermission() }
  }

  private static var notificationSettings: URL? {
    #if os(macOS)
      URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")
    #else
      URL(string: UIApplication.openNotificationSettingsURLString)
    #endif
  }

  private var policy: UpdatePolicy { model.policy }

  private var checking: some View {
    ShadowGroupedSection {
      toggle(Text("Check When You Open the App", tableName: "Settings"), isOn: policy.schedule == .daily, identifier: SettingsAccessibilityID.checksInBackground) { on in
        await model.setChecksInBackground(on)
      }
      Divider()
      toggle(Text("Wi-Fi Only", tableName: "Settings"), isOn: policy.checksOnWiFiOnly, identifier: SettingsAccessibilityID.wifiOnly) { on in
        await model.setChecksOnWiFiOnly(on)
      }
      .disabled(policy.schedule != .daily)
      Divider()
      toggle(Text("Notify About New Chapters", tableName: "Settings"), isOn: model.notifies, identifier: SettingsAccessibilityID.notifies) { on in
        await model.setNotifies(on)
      }
      .disabled(policy.schedule != .daily)
      if model.notificationsDenied {
        ShadowCallout(
          Text("Notifications are off", tableName: "Settings"),
          message: Text("Turn on notifications for Shadow Reader in the system’s Settings to hear about new chapters.", tableName: "Settings"), intent: .warning,
          identifier: SettingsAccessibilityID.notificationsDenied
        ) {
          if let settings = Self.notificationSettings {
            Button {
              openURL(settings)
            } label: {
              Text("Open Settings", tableName: "Settings")
            }
            .accessibilityIdentifier(SettingsAccessibilityID.openNotificationSettings)
          }
        }
        .padding(Spacing.space3)
      }
    } header: {
      ShadowSectionHeader(Text("Checking", tableName: "Settings"))
    } footer: {
      Text(
        "Only novels you follow are checked, when you open the app: once a day, and again within hours when a catalog couldn’t be reached. A check fetches each catalog’s list of changes and the details of the novels you follow there, so the catalog can see which ones you follow. These settings apply to all your devices.",
        tableName: "Settings")
    }
  }

  private var downloading: some View {
    ShadowGroupedSection {
      toggle(
        Text("Download New Chapters Automatically", tableName: "Settings"), caption: Text("For novels you’re reading", tableName: "Settings"),
        isOn: policy.downloadsAutomatically, identifier: SettingsAccessibilityID.downloadsAutomatically
      ) { on in await model.setDownloadsAutomatically(on) }
      .disabled(policy.schedule != .daily)
      Divider()
      HStack(spacing: Spacing.space2) {
        Text("Largest Automatic Download", tableName: "Settings").shadowFont(.body)
        Spacer(minLength: Spacing.space2)
        Picker(
          selection: Binding(get: { policy.automaticDownloadLimitBytes }, set: { bytes in Task { await model.setDownloadLimit(bytes) } })
        ) {
          ForEach(model.downloadLimits, id: \.self) { bytes in
            Text(verbatim: UpdatesText.bytes(bytes)).tag(bytes).accessibilityIdentifier(SettingsAccessibilityID.downloadLimitOption(bytes))
          }
        } label: {
          Text("Largest Automatic Download", tableName: "Settings")
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .accessibilityIdentifier(SettingsAccessibilityID.downloadLimit)
      }
      .padding(.horizontal, Spacing.space4)
      .frame(minHeight: ShadowMetrics.tapTarget)
      .disabled(!policy.downloadsAutomatically || policy.schedule != .daily)
    } header: {
      ShadowSectionHeader(Text("Downloading", tableName: "Settings"))
    } footer: {
      Text("A larger update waits in Updates for you to download it.", tableName: "Settings")
    }
  }

  @ViewBuilder
  private var followed: some View {
    let items = model.followable
    ShadowGroupedSection {
      if items.isEmpty {
        Text("Novels you add from a catalog show up here, to follow or not.", tableName: "Settings")
          .shadowFont(.subheadline)
          .foregroundStyle(ShadowColor.textSecondary)
          .padding(Spacing.space4)
          .accessibilityIdentifier(SettingsAccessibilityID.followedEmpty)
      } else {
        ForEach(items, id: \.work.novel) { item in
          toggle(Text(verbatim: item.work.title), isOn: item.work.followed, identifier: SettingsAccessibilityID.followedRow(novel: item.work.novel.text)) { on in
            await model.setFollowed(item.work.novel, on)
          }
          if item.work.novel != items.last?.work.novel { Divider() }
        }
      }
    } header: {
      ShadowSectionHeader(Text("Followed novels", tableName: "Settings"))
    }
  }

  private func toggle(_ title: Text, caption: Text? = nil, isOn: Bool, identifier: String, set: @escaping (Bool) async -> Void) -> some View {
    Toggle(isOn: Binding(get: { isOn }, set: { on in Task { await set(on) } })) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        title.shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        if let caption { caption.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      }
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(minHeight: ShadowMetrics.tapTarget)
    .accessibilityIdentifier(identifier)
  }
}
