import FolioCore
import SwiftUI

struct WorkspaceSidebar: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    WorkspaceList(kind: .sidebar, services: services, window: window)
      #if os(iOS)
        .navigationTitle(Text(verbatim: PageWords.workspace(services.library.settings)))
      #endif
  }
}
