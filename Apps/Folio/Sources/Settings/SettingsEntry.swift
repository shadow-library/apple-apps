import ShadowAppShell
import SwiftUI

struct SettingsScreen: View {
  var body: some View { EmptyView() }
}

struct FolioSettingsScene: View {
  let vault: FolioVaultModel
  let holder: FolioServicesHolder
  let sync: SyncRuntimes
  let tabs: SettingsTabs

  var body: some View { EmptyView() }
}

extension SettingsTabs.Tab {
  static let general = Self("general")
}
