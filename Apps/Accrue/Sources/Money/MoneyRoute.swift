import AccrueCore
import Foundation
import SwiftUI

enum MoneyRoute: Hashable {
  case expense(UUID)
  case newExpense
  case newExpenseFrom(ExpensePrefill)
  case expenses(ExpenseListScope)
  case subscription(UUID)
  case newSubscription
  case budget(UUID)
  case newBudget
  case planTrip
  case goal(UUID)
  case newGoal
  case newGoalIn(CurrencyCode)
  case editGoal(UUID)
  case buyGoal(UUID)
  case preset(UUID)
  case newPreset
  case newPresetFrom(ExpensePresetDraft)
}

struct MoneyRouteView: View {
  let route: MoneyRoute
  let context: AccrueScreenContext

  var body: some View {
    switch route {
    case .expense(let id): ExpenseDetailView(id: id, context: context)
    case .newExpense: ExpenseFormScreen(editing: nil, context: context)
    case .newExpenseFrom(let prefill): ExpenseFormScreen(editing: nil, prefill: prefill, context: context)
    case .expenses(let scope): ExpensesView(scope: scope, context: context)
    case .subscription(let id): SubscriptionFormScreen(editing: id, context: context)
    case .newSubscription: SubscriptionFormScreen(editing: nil, context: context)
    case .budget(let id): BudgetFormScreen(editing: id, context: context)
    case .newBudget: BudgetFormScreen(editing: nil, context: context)
    case .planTrip: BudgetFormScreen(editing: nil, plansTrip: true, context: context)
    case .goal(let id): GoalView(id: id, context: context)
    case .newGoal: GoalFormScreen(editing: nil, context: context)
    case .newGoalIn(let currency): GoalFormScreen(editing: nil, currency: currency, context: context)
    case .editGoal(let id): GoalFormScreen(editing: id, context: context)
    case .buyGoal(let id): ExpenseFormScreen(editing: nil, buying: id, context: context)
    case .preset(let id): ExpensePresetFormScreen(editing: id, context: context)
    case .newPreset: ExpensePresetFormScreen(editing: nil, context: context)
    case .newPresetFrom(let draft): ExpensePresetFormScreen(editing: nil, initial: draft, context: context)
    }
  }
}
