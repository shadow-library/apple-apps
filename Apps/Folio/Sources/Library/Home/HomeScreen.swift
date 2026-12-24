import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Where a window begins. A compact one has no sidebar, so there it is the workspace itself.
struct HomeScreen: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    // A narrow column of a split view calls itself compact too.
    if sizeClass == .compact, window.navigator.layout != .columns {
      WorkspaceList(kind: .screen, services: services, window: window)
        .navigationTitle(Text(verbatim: PageWords.workspace(services.library.settings)))
        .toolbar { ToolbarItem { SyncStatusIndicator().shadowBarItem() } }
        .shadowScreen(.root)
    } else {
      StartPage(services: services, window: window).navigationTitle(Text("Home", tableName: "Workspace")).shadowScreen(.root)
    }
  }
}
