import SwiftUI

enum CatalogAppearance: String, CaseIterable, Identifiable, Sendable {
  static let defaultsKey = "com.shadow.apps.catalog.appearance"

  case system
  case light
  case dark

  var id: String { rawValue }

  var title: LocalizedStringKey {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  var systemImage: String {
    switch self {
    case .system: "circle.lefthalf.filled"
    case .light: "sun.max"
    case .dark: "moon"
    }
  }

  var colorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}
