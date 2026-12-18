import Foundation

enum AccrueDestination: String, CaseIterable, Hashable, Identifiable, Sendable {
  case overview
  case expenses
  case budgets
  case subscriptions
  case savings
  case categories
  case presets
  case ask
  case settings

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .overview: LocalizedStringResource("Overview", table: "Navigation")
    case .expenses: LocalizedStringResource("Expenses", table: "Navigation")
    case .budgets: LocalizedStringResource("Budgets", table: "Navigation")
    case .subscriptions: LocalizedStringResource("Subscriptions", table: "Navigation")
    case .savings: LocalizedStringResource("Savings", table: "Navigation")
    case .categories: LocalizedStringResource("Categories", table: "Navigation")
    case .presets: LocalizedStringResource("Presets", table: "Navigation")
    case .ask: LocalizedStringResource("Ask", table: "Navigation")
    case .settings: LocalizedStringResource("Settings", table: "Navigation")
    }
  }

  var systemImage: String {
    switch self {
    case .overview: "chart.bar.xaxis"
    case .expenses: "creditcard"
    case .budgets: "chart.pie"
    case .subscriptions: "repeat"
    case .savings: "target"
    case .categories: "tag"
    case .presets: "bolt"
    case .ask: "bubble.left.and.text.bubble.right"
    case .settings: "gearshape"
    }
  }

  var section: AccrueSection {
    switch self {
    case .overview, .expenses, .budgets, .subscriptions, .savings: .money
    case .categories, .presets: .organize
    case .ask, .settings: .footer
    }
  }

  /// The tab whose stack shows this destination, at its root or pushed from it.
  var tab: AccrueTab {
    switch self {
    case .overview, .ask, .settings: .overview
    case .expenses, .categories, .presets: .expenses
    case .budgets: .budgets
    case .subscriptions: .subscriptions
    case .savings: .savings
    }
  }

  static func destinations(in section: AccrueSection) -> [AccrueDestination] { allCases.filter { $0.section == section } }
}

enum AccrueSection: CaseIterable, Hashable, Identifiable, Sendable {
  case money
  case organize
  case footer

  var id: Self { self }

  var title: LocalizedStringResource? {
    switch self {
    case .money, .footer: nil
    case .organize: LocalizedStringResource("Organize", table: "Navigation")
    }
  }
}

enum AccrueTab: String, CaseIterable, Hashable, Identifiable, Sendable {
  case overview
  case expenses
  case budgets
  case subscriptions
  case savings

  var id: Self { self }

  var root: AccrueDestination {
    switch self {
    case .overview: .overview
    case .expenses: .expenses
    case .budgets: .budgets
    case .subscriptions: .subscriptions
    case .savings: .savings
    }
  }
}
