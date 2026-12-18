import SwiftUI

extension FocusedValues {
  @Entry var accrueNavigator: AccrueNavigator?
}

enum AccrueAdd: CaseIterable {
  case expense
  case budget
  case subscription
  case goal

  var title: LocalizedStringResource {
    switch self {
    case .expense: LocalizedStringResource("Add Expense", table: "Navigation")
    case .budget: LocalizedStringResource("Add Budget", table: "Navigation")
    case .subscription: LocalizedStringResource("Add Subscription", table: "Navigation")
    case .goal: LocalizedStringResource("Add Goal", table: "Navigation")
    }
  }

  var shortcut: KeyboardShortcut {
    switch self {
    case .expense: KeyboardShortcut("e", modifiers: [.command, .option])
    case .budget: KeyboardShortcut("b", modifiers: [.command, .option])
    case .subscription: KeyboardShortcut("u", modifiers: [.command, .option])
    case .goal: KeyboardShortcut("g", modifiers: [.command, .option])
    }
  }

  var destination: AccrueDestination {
    switch self {
    case .expense: .expenses
    case .budget: .budgets
    case .subscription: .subscriptions
    case .goal: .savings
    }
  }

  var route: MoneyRoute {
    switch self {
    case .expense: .newExpense
    case .budget: .newBudget
    case .subscription: .newSubscription
    case .goal: .newGoal
    }
  }
}

extension AccrueDestination {
  fileprivate var goShortcut: KeyboardShortcut? {
    switch self {
    case .overview: KeyboardShortcut("1")
    case .expenses: KeyboardShortcut("2")
    case .budgets: KeyboardShortcut("3")
    case .subscriptions: KeyboardShortcut("4")
    case .savings: KeyboardShortcut("5")
    case .categories, .presets, .ask, .settings: nil
    }
  }
}

struct AccrueCommands: Commands {
  private static let goDestinations = AccrueDestination.allCases.filter { $0 != .settings }

  @FocusedValue(\.accrueNavigator) private var navigator

  var body: some Commands {
    CommandGroup(after: .newItem) {
      Divider()
      ForEach(AccrueAdd.allCases, id: \.self) { add in
        Button {
          navigator?.add(add)
        } label: {
          Text(add.title)
        }
        .keyboardShortcut(add.shortcut)
        .disabled(navigator == nil)
      }
    }
    #if os(macOS)
      SidebarCommands()
    #endif
    CommandMenu(Text("Go", tableName: "Navigation")) {
      ForEach(Self.goDestinations) { destination in
        Button {
          navigator?.open(destination)
        } label: {
          Text(destination.title)
        }
        .keyboardShortcut(destination.goShortcut)
        .disabled(navigator == nil)
      }
    }
    CommandGroup(replacing: .help) {}
  }
}
