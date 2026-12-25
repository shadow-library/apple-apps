import ShadowAppShell
import ShadowStore
import SwiftUI

/// The Settings screen's ways to Sync and AI settings: pushed pages on iPhone and iPad, the Settings window's tabs on the Mac. Reminders are pushed on
/// every device, since the choice belongs to the device in hand.
struct AccrueSettingsLinks: View {
  let store: VaultStore
  @Environment(ReminderScheduler.self) private var reminders: ReminderScheduler?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  #if os(macOS)
    @Environment(SettingsTabs.self) private var tabs
    @Environment(\.openSettings) private var openSettings
  #else
    @Environment(SyncRuntimes.self) private var sync
    @Environment(AIServices.self) private var services
  #endif

  var body: some View {
    if dynamicTypeSize.isAccessibilitySize {
      links.labelStyle(.titleOnly)
    } else {
      links
    }
  }

  @ViewBuilder private var links: some View {
    #if os(macOS)
      Button {
        open(.sync)
      } label: {
        syncLabel
      }
      .accessibilityIdentifier(SettingsAccessibilityID.rootSync)
      Button {
        open(.ai)
      } label: {
        aiLabel
      }
      .accessibilityIdentifier(SettingsAccessibilityID.rootAi)
    #else
      NavigationLink {
        SyncSettingsView(sync: sync).navigationTitle(Text("Sync", tableName: "Settings"))
      } label: {
        syncLabel
      }
      .accessibilityIdentifier(SettingsAccessibilityID.rootSync)
      NavigationLink {
        AISettingsView(services: services, store: store).navigationTitle(Text("AI Settings", tableName: "AI"))
      } label: {
        aiLabel
      }
      .accessibilityIdentifier(SettingsAccessibilityID.rootAi)
    #endif
    if let reminders {
      NavigationLink {
        RemindersSettingsView(scheduler: reminders)
      } label: {
        remindersLabel
      }
      .accessibilityLabel(Text("Reminders", tableName: "Reminders"))
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier(SettingsAccessibilityID.rootReminders)
    }
  }

  #if os(macOS)
    private func open(_ tab: SettingsTabs.Tab) {
      tabs.selected = tab
      tabs.syncKeys = nil
      openSettings()
    }
  #endif

  private var syncLabel: some View {
    Label {
      Text("Sync", tableName: "Settings")
    } icon: {
      Image(systemName: "arrow.triangle.2.circlepath")
    }
  }

  private var remindersLabel: some View {
    Label {
      Text("Reminders", tableName: "Reminders")
    } icon: {
      Image(systemName: "bell")
    }
  }

  private var aiLabel: some View {
    Label {
      Text("AI Settings", tableName: "AI")
    } icon: {
      Image(systemName: "sparkles")
    }
  }
}
