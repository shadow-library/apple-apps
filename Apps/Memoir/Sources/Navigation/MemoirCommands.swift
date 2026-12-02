import SwiftUI

extension FocusedValues {
  @Entry var memoirNavigator: MemoirNavigator?
}

enum MemoirAdd: CaseIterable {
  case quest
  case expense
  case meal
  case budget
  case goal
  case subscription

  var title: LocalizedStringResource {
    switch self {
    case .quest: LocalizedStringResource("New Quest", table: "Navigation")
    case .expense: LocalizedStringResource("Add Expense", table: "Navigation")
    case .meal: LocalizedStringResource("Add Meal", table: "Navigation")
    case .budget: LocalizedStringResource("Add Budget", table: "Navigation")
    case .goal: LocalizedStringResource("Add Goal", table: "Navigation")
    case .subscription: LocalizedStringResource("Add Subscription", table: "Navigation")
    }
  }

  var shortcut: KeyboardShortcut {
    switch self {
    case .quest: KeyboardShortcut("n", modifiers: [.command, .option, .shift])
    case .expense: KeyboardShortcut("e", modifiers: [.command, .option])
    case .meal: KeyboardShortcut("l", modifiers: [.command, .option])
    case .budget: KeyboardShortcut("b", modifiers: [.command, .option])
    case .goal: KeyboardShortcut("g", modifiers: [.command, .option])
    case .subscription: KeyboardShortcut("u", modifiers: [.command, .option])
    }
  }

  var destination: MemoirDestination {
    switch self {
    case .quest: .quests
    case .expense, .budget, .goal, .subscription: .money
    case .meal: .meals
    }
  }

  var routes: [MemoirRoute] {
    switch self {
    case .quest: [.quest(.new)]
    case .expense: [.money(.newExpense)]
    case .meal: []
    case .budget: [.money(.budgets), .money(.newBudget)]
    case .goal: [.money(.goals), .money(.newGoal)]
    case .subscription: [.money(.subscriptions), .money(.newSubscription)]
    }
  }
}

extension MemoirDestination {
  fileprivate var goShortcut: KeyboardShortcut? {
    switch self {
    case .today: KeyboardShortcut("1")
    case .planningBoard: KeyboardShortcut("2")
    case .quests: KeyboardShortcut("3")
    case .journal: KeyboardShortcut("4")
    case .meals: KeyboardShortcut("5")
    case .money: KeyboardShortcut("6")
    case .history: KeyboardShortcut("7")
    case .insights: KeyboardShortcut("8")
    case .hero: KeyboardShortcut("9")
    case .weight, .bodyAndHealth, .sideQuests, .weeklyReview, .ask, .settings: nil
    }
  }
}

struct MemoirCommands: Commands {
  private static let goDestinations = MemoirNavigationMap.all.destinations.filter { $0 != .settings }

  @FocusedValue(\.memoirNavigator) private var navigator

  var body: some Commands {
    CommandGroup(after: .newItem) {
      Divider()
      ForEach(MemoirAdd.allCases, id: \.self) { add in
        Button {
          perform(add)
        } label: {
          Text(add.title)
        }
        .keyboardShortcut(add.shortcut)
        .disabled(!shows(add.destination))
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
        .disabled(!shows(destination))
      }
    }
    CommandGroup(replacing: .help) {}
  }

  private func shows(_ destination: MemoirDestination) -> Bool {
    navigator?.map.shows(destination) ?? false
  }

  private func perform(_ add: MemoirAdd) {
    if add == .meal {
      navigator?.addMeal()
    } else {
      navigator?.open(add.destination, pushing: add.routes)
    }
  }
}
