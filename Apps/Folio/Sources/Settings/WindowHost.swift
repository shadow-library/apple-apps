import ShadowDesignSystem
import SwiftUI

extension View {
  /// Gives screens what a window onto the workspace gives them where there is none: in the Mac’s settings and before the first start is over. A place they open goes to
  /// `open`.
  func hostsWindow(_ window: FolioWindowModel, services: FolioServices, open: @escaping (FolioPlace) -> Void) -> some View {
    modifier(WindowHost(window: window, services: services, open: open))
  }
}

private struct WindowHost: ViewModifier {
  let window: FolioWindowModel
  let services: FolioServices
  let open: (FolioPlace) -> Void

  func body(content: Content) -> some View {
    content
      .shadowToastPresenter(window.toasts)
      .presents(window, services: services)
      .environment(services)
      .onChange(of: window.navigator.place) { _, place in
        guard place != .home else { return }
        window.navigator.restore(root: .home, path: [])
        open(place)
      }
  }
}
