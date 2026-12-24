import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

struct RemindersSettingsView: View {
  let scheduler: ReminderScheduler
  @Environment(\.openURL) private var openURL

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        ShadowGroupedSection {
          Toggle(isOn: Binding(get: { scheduler.isOnThisDevice }, set: { scheduler.setOnThisDevice($0) })) {
            Text("Remind me on this device", tableName: "Reminders")
          }
          .accessibilityIdentifier(RemindersAccessibilityID.settingsToggle)
          .padding(Spacing.space3)
        } footer: {
          VStack(alignment: .leading, spacing: Spacing.space2) {
            Text(
              "Subscriptions with a reminder turned on notify you at 9 in the morning on the devices where this is on. Each device keeps its own choice.",
              tableName: "Reminders")
            Text(
              "A charge you confirm on another device stops reminding here once the change syncs; a reminder due before then may still arrive.",
              tableName: "Reminders")
            Text("Shadow Accrue never notifies you about what you spent or about time away from the app.", tableName: "Reminders")
          }
        }
        if scheduler.isOnThisDevice { notes }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .navigationTitle(Text("Reminders", tableName: "Reminders"))
    .shadowScreen(.pushed)
    .task { await scheduler.refreshAuthorization() }
  }

  @ViewBuilder
  private var notes: some View {
    switch scheduler.authorization {
    case .denied:
      ShadowCallout(
        Text("Notifications are off for Shadow Accrue", tableName: "Reminders"),
        message: Text("Allow notifications in Settings to get reminders on this device.", tableName: "Reminders"), intent: .warning,
        systemImage: "bell.slash"
      ) {
        if let url = Self.notificationSettings {
          Button {
            openURL(url)
          } label: {
            Text("Open Settings", tableName: "Reminders")
          }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(RemindersAccessibilityID.settingsOpenSystemSettings)
        }
      }
      .accessibilityIdentifier(RemindersAccessibilityID.settingsDenied)
    case .notDetermined:
      ShadowCallout(
        Text("Reminders need your permission", tableName: "Reminders"),
        message: Text("Allow notifications so this device can remind you before a subscription renews.", tableName: "Reminders"), intent: .neutral,
        systemImage: "bell"
      ) {
        Button {
          scheduler.askForPermission()
        } label: {
          Text("Allow Notifications…", tableName: "Reminders")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(RemindersAccessibilityID.settingsAllow)
      }
      .accessibilityIdentifier(RemindersAccessibilityID.settingsNotDetermined)
    case .allowed:
      Text("\(scheduler.upcoming) reminders are set on this device for the coming week.", tableName: "Reminders")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        .accessibilityIdentifier(RemindersAccessibilityID.settingsScheduledCount)
    case nil:
      EmptyView()
    }
    if scheduler.omitted > 0 {
      ShadowCallout(
        Text("Some reminders are waiting", tableName: "Reminders"),
        message: Text(
          "\(scheduler.omitted) more reminders this week don’t fit yet. Shadow Accrue schedules them the next time it’s open after earlier ones have arrived.",
          tableName: "Reminders"),
        intent: .info, systemImage: "clock"
      )
      .accessibilityIdentifier(RemindersAccessibilityID.settingsOmitted)
    }
  }

  private static var notificationSettings: URL? {
    #if os(macOS)
      URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? AppIdentity.accrue.id)")
    #else
      URL(string: UIApplication.openNotificationSettingsURLString)
    #endif
  }
}

#Preview {
  NavigationStack {
    RemindersSettingsView(
      scheduler: ReminderScheduler(
        notifications: InertReminderNotifications(), setting: ReminderDeviceSetting(defaults: UserDefaults(suiteName: "com.shadow.apps.accrue.previews") ?? .standard),
        restartOn: []))
  }
  .shadowTheme()
}
