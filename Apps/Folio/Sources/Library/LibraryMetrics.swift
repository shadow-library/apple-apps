import CoreGraphics
import ShadowDesignSystem
import SwiftUI

nonisolated enum LibraryMetrics {
  /// A list has no height of its own, and a Mac sheet is as tall as what is in it.
  static var sheetListHeight: CGFloat? {
    #if os(macOS)
      360
    #else
      nil
    #endif
  }

  /// The same for the icons, which come in after the sheet has opened and do not make it larger any more.
  static var sheetPickerHeight: CGFloat? {
    #if os(macOS)
      420
    #else
      nil
    #endif
  }

  /// The same for a sheet with a few fields.
  static var sheetWidth: CGFloat? {
    #if os(macOS)
      420
    #else
      nil
    #endif
  }

  static var fieldsSheetStyle: ShadowSheetStyle {
    #if os(macOS)
      .partial
    #else
      .form
    #endif
  }

  static let homeWidth: CGFloat = 960
  static let listWidth: CGFloat = 720
}

private struct ScreenList: ViewModifier {
  @State private var width: CGFloat = 0

  func body(content: Content) -> some View {
    list(content)
      .safeAreaPadding(.horizontal, max((width - LibraryMetrics.listWidth) / 2, 0))
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }

  /// On the Mac the grouped style has the ground of a card, and a screen that of the pages around it.
  private func list(_ content: Content) -> some View {
    #if os(macOS)
      content
        .listStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, ShadowMetrics.rowHeight)
        .listRowSeparatorTint(ShadowColor.borderDefault)
        .listSectionSeparatorTint(ShadowColor.borderDefault)
    #else
      content.shadowListStyle(.grouped)
    #endif
  }
}

extension View {
  /// The list of a whole screen, with its rows in a column in the middle of a wide window, where a row's buttons stay near its name.
  func screenListStyle() -> some View { modifier(ScreenList()) }

  /// A sheet with a few fields is only as tall as they are, so that they stay above the keyboard.
  func fieldsSheet() -> some View {
    #if os(macOS)
      frame(width: LibraryMetrics.sheetWidth, alignment: .topLeading)
    #else
      frame(maxWidth: .infinity, alignment: .topLeading).padding(.bottom, Spacing.space4).shadowFittedDetents()
    #endif
  }
}
