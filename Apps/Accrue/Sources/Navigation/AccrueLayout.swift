import SwiftUI

enum AccrueLayout: Equatable, Sendable {
  case sidebar
  case tabs

  init(sizeClass: UserInterfaceSizeClass?) {
    self = sizeClass == .compact ? .tabs : .sidebar
  }
}
