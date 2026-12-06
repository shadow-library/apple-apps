import SwiftUI

enum ReaderTab: String, CaseIterable, Identifiable {
  case library
  case browse
  case search
  case settings

  var id: String { rawValue }

  var title: LocalizedStringKey {
    switch self {
    case .library: "Library"
    case .browse: "Browse"
    case .search: "Search"
    case .settings: "Settings"
    }
  }

  var systemImage: String {
    switch self {
    case .library: "books.vertical"
    case .browse: "square.grid.2x2"
    case .search: "magnifyingglass"
    case .settings: "gearshape"
    }
  }
}
