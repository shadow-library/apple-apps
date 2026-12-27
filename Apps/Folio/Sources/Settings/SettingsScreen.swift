import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The settings on iPhone and iPad. On the Mac they are a window of their own, with the same pages.
struct SettingsScreen: View {
  var body: some View {
    Form {
      Section {
        ForEach([SettingsPage.general, .schedule], id: \.self) { SettingsPageLink(page: $0) }
      }
      Section {
        ForEach([SettingsPage.sync, .data, .recovery], id: \.self) { SettingsPageLink(page: $0) }
      }
      Section {
        SettingsPageLink(page: .about)
      } footer: {
        ShadowSectionFooter(Text("What leaves this device is listed there.", tableName: "Settings"))
      }
    }
    .formStyle(.grouped)
    .navigationTitle(Text("Settings", tableName: "Settings"))
    .shadowScreen(.root)
  }
}

/// Opens a page of the settings from another one.
struct SettingsPageLink: View {
  let page: SettingsPage

  var body: some View {
    NavigationLink(value: FolioPlace.settingsPage(page)) {
      Label {
        Text(page.title)
      } icon: {
        Image(systemName: page.systemImage).foregroundStyle(ShadowColor.accentText)
      }
    }
    .accessibilityIdentifier(SettingsAccessibilityID.link(page.rawValue))
  }
}

struct SettingsPageView: View {
  let page: SettingsPage

  var body: some View {
    switch page {
    case .general: GeneralPage().navigationTitle(Text(page.title))
    case .sync: SyncPage().navigationTitle(Text(page.title))
    case .data: DataPage().navigationTitle(Text(page.title))
    case .backups: BackupsView().navigationTitle(Text(page.title)).settingsWindowPage()
    case .recovery: RecoveryPage().navigationTitle(Text(page.title))
    case .schedule: SchedulePage().navigationTitle(Text(page.title)).settingsWindowPage()
    case .delete: DeleteWorkspacePage().navigationTitle(Text(page.title)).settingsWindowPage()
    case .about: AboutView(identity: .folio, disclosures: AboutDisclosure.folio)
    }
  }
}

private struct SyncPage: View {
  @Environment(FolioServices.self) private var services

  var body: some View { SyncSettingsView(sync: services.sync).shadowScreen(.pushed) }
}

/// The sync settings over another screen, opened at the keys when `start` says so.
struct SyncSheet: View {
  let sync: SyncRuntimes
  @State private var keys: SyncKeysStart?
  @Environment(\.dismiss) private var dismiss

  init(sync: SyncRuntimes, start: SyncKeysStart? = nil) {
    self.sync = sync
    _keys = State(initialValue: start)
  }

  var body: some View {
    NavigationStack {
      SyncSettingsView(sync: sync, keysRoute: $keys)
        .navigationTitle(Text(SettingsPage.sync.title))
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button {
              dismiss()
            } label: {
              Text("Done", tableName: "Settings")
            }
            .accessibilityIdentifier(SettingsAccessibilityID.syncDone)
          }
        }
    }
    #if os(macOS)
      .frame(minWidth: 520, idealWidth: 600, minHeight: 480, idealHeight: 640)
    #endif
    .shadowTheme()
  }
}

extension View {
  func settingsForm() -> some View { formStyle(.grouped).shadowScreen(.pushed) }
}

extension AboutDisclosure {
  /// Shadow Folio sends nothing but its sync, so the family’s own sentences say all of it.
  static var folio: [AboutDisclosure] { [.sync(app: .folio), .syncKeychain(app: .folio), .storageAccounts(app: .folio), .nothingElse(app: .folio)] }
}
