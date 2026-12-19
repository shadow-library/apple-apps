import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// iPhone gets the tab bar, iPad at regular width and the Mac the sidebar.
struct AccrueShell: View {
  let context: AccrueScreenContext
  @State private var navigator = AccrueNavigator()
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    Group {
      switch AccrueLayout(sizeClass: sizeClass) {
      case .sidebar: AccrueSidebarShell(context: context, navigator: navigator)
      case .tabs: AccrueTabShell(context: context, navigator: navigator)
      }
    }
    .onChange(of: AccrueLayout(sizeClass: sizeClass), initial: true) { _, layout in navigator.layout = layout }
    .environment(navigator)
    .scrollDismissesKeyboard(.immediately)
    .focusedSceneValue(\.accrueNavigator, navigator)
  }
}

#Preview {
  if let context = try? AccrueScreenContext.inMemory() {
    AccrueShell(context: context).environment(SyncRuntimes(identity: .accrue, factory: nil)).shadowTheme()
  }
}
