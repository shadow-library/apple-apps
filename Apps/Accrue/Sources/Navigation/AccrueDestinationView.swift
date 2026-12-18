import SwiftUI

struct AccrueDestinationView: View {
  let destination: AccrueDestination
  let context: AccrueScreenContext
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  var body: some View {
    screen.onChange(of: navigator?.pendingRoutes, initial: true) { navigator?.consumePendingRoutes(for: destination) }
  }

  @ViewBuilder
  private var screen: some View {
    switch destination {
    case .overview: OverviewView(context: context)
    case .expenses: ExpensesView(context: context)
    case .budgets: BudgetsView(context: context)
    case .subscriptions: SubscriptionsView(context: context)
    case .savings: SavingsView(context: context)
    case .categories: CategoriesView(context: context)
    case .presets: ExpensePresetsView(context: context)
    case .ask: AskView(context: context)
    case .settings: SettingsView(context: context)
    }
  }
}
