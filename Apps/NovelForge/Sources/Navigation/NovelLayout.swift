import SwiftUI

enum NovelLayout: Equatable, Sendable {
  case regular
  case compact

  init(sizeClass: UserInterfaceSizeClass?) {
    self = sizeClass == .compact ? .compact : .regular
  }
}

struct LibraryColumns {
  private static let minimumSideBySideWidth: CGFloat = 1024

  private var restoresLibrary = false

  /// Where the three columns do not fit, `.all` lays the library over the sections column instead of beside it.
  static func fit(_ size: CGSize) -> Bool {
    size.width > size.height && size.width >= minimumSideBySideWidth
  }

  mutating func select(from current: NavigationSplitViewVisibility, fits: Bool) -> NavigationSplitViewVisibility {
    restoresLibrary = !fits && (current == .doubleColumn || current == .all)
    if fits, current == .doubleColumn { return .all }
    if !fits, current == .all { return .doubleColumn }
    return current
  }

  mutating func resize(from current: NavigationSplitViewVisibility, fits: Bool) -> NavigationSplitViewVisibility {
    if !fits {
      guard current == .all else { return current }
      restoresLibrary = true
      return .doubleColumn
    }
    defer { restoresLibrary = false }
    return restoresLibrary && current == .doubleColumn ? .all : current
  }
}
