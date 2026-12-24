import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The icon the owner gave the workspace, beside its name, and the way to where both are changed. On iPhone and iPad the name is the title of the screen, so the icon
/// stands alone in the bar; a Mac's sidebar has no title, so there it is a row with the name.
struct WorkspaceMark: View {
  let settings: SettingsRecord
  @Environment(FolioWindowModel.self) private var window
  #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    @Environment(SettingsTabs.self) private var tabs
  #endif

  /// A workspace with neither a name nor an icon has nothing to show.
  static func isShown(for settings: SettingsRecord) -> Bool {
    #if os(macOS)
      settings.icon != nil || !settings.name.isEmpty
    #else
      settings.icon != nil
    #endif
  }

  var body: some View {
    Button(action: open) {
      HStack(spacing: Spacing.space2) {
        if let icon = settings.icon { PageIconView(icon: icon, variant: .folder, side: Spacing.space5) }
        #if os(macOS)
          Text(verbatim: PageWords.workspace(settings)).shadowFont(.headline).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        #endif
      }
      .contentShape(Rectangle())
    }
    #if os(macOS)
      .buttonStyle(.plain)
      .selectionDisabled()
    #endif
    .help(Text("Workspace Settings", tableName: "Workspace"))
    .accessibilityLabel(Text("Workspace Settings", tableName: "Workspace"))
    .accessibilityValue(Text(verbatim: PageWords.workspace(settings)))
    .accessibilityIdentifier(LibraryAccessibilityID.sidebarWorkspace)
  }

  private func open() {
    #if os(macOS)
      tabs.selected = .general
      openSettings()
    #else
      window.navigator.open(.settingsPage(.general))
    #endif
  }
}
