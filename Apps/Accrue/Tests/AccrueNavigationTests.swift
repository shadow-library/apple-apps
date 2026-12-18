import SwiftUI
import Testing

@testable import Accrue

@MainActor
@Suite("AccrueDestination", TestTimeLimit.quick)
struct AccrueNavigationTests {
  @Test("should group the sidebar into money, Organize and an untitled footer")
  func groupsSidebar() {
    #expect(AccrueSection.allCases == [.money, .organize, .footer])
    #expect(AccrueDestination.destinations(in: .money) == [.overview, .expenses, .budgets, .subscriptions, .savings])
    #expect(AccrueDestination.destinations(in: .organize) == [.categories, .presets])
    #expect(AccrueDestination.destinations(in: .footer) == [.ask, .settings])
    #expect(AccrueSection.allCases.map { $0.title.map { String(localized: $0) } } == [nil, "Organize", nil])
  }

  @Test("should list every destination in exactly one sidebar section")
  func coversEveryDestinationOnce() {
    let listed = AccrueSection.allCases.flatMap(AccrueDestination.destinations(in:))
    #expect(listed.count == AccrueDestination.allCases.count)
    #expect(Set(listed) == Set(AccrueDestination.allCases))
  }

  @Test("should order the iPhone tabs as the sidebar's money section, each at the root of its own tab")
  func ordersTabs() {
    #expect(AccrueTab.allCases == [.overview, .expenses, .budgets, .subscriptions, .savings])
    #expect(AccrueTab.allCases.map(\.root) == AccrueDestination.destinations(in: .money))
    for tab in AccrueTab.allCases { #expect(tab.root.tab == tab) }
  }

  @Test("should reach the screens without a tab of their own from the overview or from expenses")
  func placesTheOtherScreens() {
    #expect([AccrueDestination.ask, .settings].allSatisfy { $0.tab == .overview })
    #expect([AccrueDestination.categories, .presets].allSatisfy { $0.tab == .expenses })
  }

  @Test("should show each screen's title and a symbol of its own")
  func showsLabels() {
    let titles = AccrueDestination.allCases.map { String(localized: $0.title) }
    #expect(titles == ["Overview", "Expenses", "Budgets", "Subscriptions", "Savings", "Categories", "Presets", "Ask", "Settings"])
    #expect(Set(AccrueDestination.allCases.map(\.systemImage)).count == AccrueDestination.allCases.count)
  }

  @Test("should map a size class to the tab bar only when compact")
  func mapsLayout() {
    #expect(AccrueLayout(sizeClass: .compact) == .tabs)
    #expect(AccrueLayout(sizeClass: .regular) == .sidebar)
    #expect(AccrueLayout(sizeClass: nil) == .sidebar)
  }

  @Test("should name every add and give it a shortcut of its own that is not New Window's")
  func namesAdds() {
    #expect(AccrueAdd.allCases.map { String(localized: $0.title) } == ["Add Expense", "Add Budget", "Add Subscription", "Add Goal"])
    let shortcuts = AccrueAdd.allCases.map(\.shortcut)
    #expect(Set(shortcuts).count == shortcuts.count)
    #expect(shortcuts.allSatisfy { $0.key != "n" && $0.modifiers == [.command, .option] })
  }

  @Test("should read a destination only from a destination's route")
  func readsDestinations() {
    #expect(AccrueRoute.destination(.presets).destination == .presets)
    #expect(AccrueRoute.money(.newExpense).destination == nil)
    #expect(AccrueRoute.settings(.about).destination == nil)
  }
}
