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
    if sizeClass == .compact {
      WorkspaceList(kind: .screen, services: services, window: window)
        .navigationTitle(workspaceName)
        .toolbar { ToolbarItem { SyncStatusIndicator().shadowBarItem() } }
        .shadowScreen(.root)
    } else {
      StartPage(services: services, window: window).navigationTitle(Text("Home", tableName: "Workspace")).shadowScreen(.root)
    }
  }

  private var workspaceName: Text {
    guard let name = services.library.settings?.name, !name.isEmpty else { return Text("Workspace", tableName: "Workspace") }
    return Text(verbatim: name)
  }
}
