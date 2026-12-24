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
}

extension View {
  /// A sheet with a few fields is only as tall as they are, so that they stay above the keyboard.
  func fieldsSheet() -> some View {
    #if os(macOS)
      frame(width: LibraryMetrics.sheetWidth, alignment: .topLeading)
    #else
      frame(maxWidth: .infinity, alignment: .topLeading).padding(.bottom, Spacing.space4).shadowFittedDetents()
    #endif
  }
}
