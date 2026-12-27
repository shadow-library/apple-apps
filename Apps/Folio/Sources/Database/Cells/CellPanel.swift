import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// How an editor of a value or of a view leaves the screen that asked for it: a popover where there is width, a sheet where there is not.
extension View {
  /// A panel that sizes itself passes no width.
  func databasePopover<Content: View>(
    isPresented: Binding<Bool>, title: Text, closeIdentifier: String, width: CGFloat? = 320, arrowEdge: Edge = .bottom, sheetStyle: ShadowSheetStyle = .partial,
    @ViewBuilder content: @escaping () -> Content
  ) -> some View {
    modifier(
      DatabasePopover(
        isPresented: isPresented, title: title, closeIdentifier: closeIdentifier, width: width, arrowEdge: arrowEdge, sheetStyle: sheetStyle, panel: content))
  }
}

struct DatabasePopover<Panel: View>: ViewModifier {
  @Binding var isPresented: Bool
  let title: Text
  let closeIdentifier: String
  let width: CGFloat?
  let arrowEdge: Edge
  let sheetStyle: ShadowSheetStyle
  @ViewBuilder let panel: () -> Panel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(FolioWindowModel.self) private var window

  func body(content: Content) -> some View {
    content
      .popover(isPresented: shown(whenCompact: false), arrowEdge: arrowEdge) {
        panel().frame(width: width).environment(\.isInDatabasePopover, true).presentsFailures(of: window).shadowTheme()
      }
      .sheet(isPresented: shown(whenCompact: true)) {
        panel()
          .shadowSheetHeader(title, contentInsets: .none, cancel: ShadowSheetCancel(Text("Done", tableName: "Database"), identifier: closeIdentifier) { isPresented = false })
          .shadowSheetStyle(sheetStyle)
          .shadowToastPresenter(window.toasts)
          .presentsFailures(of: window)
          .shadowTheme()
      }
  }

  /// Only the kind of presentation that is in use may say that it closed.
  private func shown(whenCompact compact: Bool) -> Binding<Bool> {
    let isCompact = sizeClass == .compact
    return Binding {
      isPresented && isCompact == compact
    } set: { shown in
      if isCompact == compact { isPresented = shown }
    }
  }
}

extension View {
  /// On iOS the window's own alert cannot come up while something it presented is on screen, so that has to show it. On the Mac it can.
  @ViewBuilder
  fileprivate func presentsFailures(of window: FolioWindowModel) -> some View {
    #if os(iOS)
      shadowAlert(
        Text(verbatim: window.failure?.headline ?? ""), isPresented: Binding(get: { window.failure != nil }, set: { if !$0 { window.failure = nil } }),
        presenting: window.failure
      ) { _ in
        Button(role: .cancel) {
        } label: {
          Text("OK", tableName: "Database")
        }
        .accessibilityIdentifier(DatabaseAccessibilityID.failureOK)
      } message: { failure in
        if let detail = failure.detail { Text(verbatim: detail) }
      }
    #else
      self
    #endif
  }
}

extension EnvironmentValues {
  /// Whether a panel is in a popover, where it draws its own title.
  @Entry var isInDatabasePopover = false
  /// Whether a row's own page shows the settings of its properties, where no view is on screen that they could change.
  @Entry var isWithoutView = false
}
