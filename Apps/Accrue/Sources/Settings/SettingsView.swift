import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct SettingsView: View {
  let context: AccrueScreenContext
  @Environment(\.demoEntry) private var demoEntry

  var body: some View {
    List {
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
