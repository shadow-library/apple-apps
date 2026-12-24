import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Where the header and the end of a page stand, in line with the words of its blocks: their column leaves room at its sides for the handles.
struct PageFrame: ViewModifier {
  static let readableWidth: CGFloat = 720

  let isFullWidth: Bool
  @Environment(\.horizontalSizeClass) private var sizeClass

  func body(content: Content) -> some View {
    let isCompact = sizeClass == .compact
    let (leading, trailing) = (Self.leading(isCompact: isCompact), Self.trailing(isCompact: isCompact))
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, leading)
      .padding(.trailing, trailing)
      .frame(maxWidth: isFullWidth && !isCompact ? .infinity : Self.readableWidth + leading + trailing)
      .frame(maxWidth: .infinity)
  }

  static func leading(isCompact: Bool) -> CGFloat { isCompact ? 28 : 64 }
  static func trailing(isCompact: Bool) -> CGFloat { isCompact ? 20 : 48 }
}

extension View {
  func pageFrame(_ layout: PageLayout) -> some View { modifier(PageFrame(isFullWidth: layout.isFullWidth)) }
}

extension PageFont {
  /// The design of the title, the same as that of the words below it.
  var titleDesign: Font.Design {
    switch self {
    case .sans: .default
    case .serif: .serif
    case .mono: .monospaced
    }
  }
}
