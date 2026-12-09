import Foundation
import MemoirCore
import SwiftUI

enum MoneyRoute: Hashable {
  case expense(UUID)
  case newExpense
  case newExpenseFrom(ExpensePrefill)
  case expenses(ExpenseListScope)
  case subscriptions
  case subscription(UUID)
  case newSubscription
  case categories
  case budgets
  case budget(UUID)
  case newBudget
  case planTrip
  case goals
  case goal(UUID)
  case newGoal
  case editGoal(UUID)
  case presets
  case preset(UUID)
  case newPreset
  case newPresetFrom(ExpensePresetDraft)
}

struct MoneyRouteView: View {
  let route: MoneyRoute
  let context: MemoirScreenContext

  var body: some View {
    switch route {
    case .expense(let id): ExpenseDetailView(id: id, context: context)
    case .newExpense: ExpenseFormScreen(editing: nil, context: context)
    case .newExpenseFrom(let prefill): ExpenseFormScreen(editing: nil, prefill: prefill, context: context)
    case .expenses(let scope): ExpensesView(scope: scope, context: context)
    case .subscriptions: SubscriptionsView(context: context)
    case .subscription(let id): SubscriptionFormScreen(editing: id, context: context)
    case .newSubscription: SubscriptionFormScreen(editing: nil, context: context)
    case .categories: CategoriesView(context: context)
    case .budgets: BudgetsView(context: context)
    case .budget(let id): BudgetFormScreen(editing: id, context: context)
    case .newBudget: BudgetFormScreen(editing: nil, context: context)
    case .planTrip: BudgetFormScreen(editing: nil, plansTrip: true, context: context)
    case .goals: GoalsView(context: context)
    case .goal(let id): GoalView(id: id, context: context)
    case .newGoal: GoalFormScreen(editing: nil, context: context)
    case .editGoal(let id): GoalFormScreen(editing: id, context: context)
    case .presets: ExpensePresetsView(context: context)
    case .preset(let id): ExpensePresetFormScreen(editing: id, context: context)
    case .newPreset: ExpensePresetFormScreen(editing: nil, context: context)
    case .newPresetFrom(let draft): ExpensePresetFormScreen(editing: nil, initial: draft, context: context)
    }
  }
}
