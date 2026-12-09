import Foundation
import MemoirCore
import Testing

@testable import Memoir

@MainActor
@Suite("MemoirNavigator", TestTimeLimit.quick)
struct MemoirNavigatorTests {
  private static let detail = MemoirRoute.quest(.detail(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000004")!))
  private static let expense = MemoirRoute.money(.expense(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000005")!))

  private func selection(_ modules: Set<MemoirModule>) throws -> ModuleSelection {
    try ModuleSelection(modules)
  }

  @Test("should open the tab holding the sidebar's screen with that screen pushed", arguments: [MemoirDestination.settings, .ask, .quests, .sideQuests])
  func carriesPushedScreenToTabs(destination: MemoirDestination) {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = destination

    navigator.layout = .tabs

    #expect(navigator.tab == destination.tab)
    #expect(navigator.paths[destination.tab] == [.destination(destination)])
  }

  @Test("should open a tab at its root when the sidebar shows that root", arguments: [MemoirDestination.today, .planningBoard, .money, .hero])
  func carriesRootToTabs(destination: MemoirDestination) {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = destination
    navigator.paths[destination.tab] = [.destination(.settings)]

    navigator.layout = .tabs

    #expect(navigator.tab == destination.tab)
    #expect(navigator.paths[destination.tab] == [])
  }

  @Test("should show the top of the tab's stack in the sidebar")
  func carriesStackTopToSidebar() {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .reflect
    navigator.push(.history, in: .reflect)
    navigator.push(.ask, in: .reflect)

    navigator.layout = .sidebar

    #expect(navigator.selection == .ask)
  }

  @Test("should show the tab's root in the sidebar when nothing is pushed, and Reflect's first screen for Reflect")
  func carriesTabRootToSidebar() {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .money

    navigator.layout = .sidebar

    #expect(navigator.selection == .money)

    navigator.layout = .tabs
    navigator.tab = .reflect
    navigator.layout = .sidebar

    #expect(navigator.selection == .history)
  }

  @Test("should keep the place through a round trip of layouts")
  func keepsPlaceThroughRoundTrip() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .weeklyReview

    navigator.layout = .tabs
    navigator.layout = .sidebar

    #expect(navigator.selection == .weeklyReview)
  }

  @Test("should leave the place alone when the layout is set to the one it has")
  func ignoresSameLayout() {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .plan
    navigator.push(.quests, in: .plan)
    navigator.selection = .hero

    navigator.layout = .tabs

    #expect(navigator.tab == .plan)
    #expect(navigator.paths[.plan] == [.destination(.quests)])
  }

  @Test("should carry the details pushed in the sidebar onto the tab's stack and back")
  func carriesDetailsBetweenLayouts() {
    let quest = MemoirRoute.quest(.detail(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000001")!))
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .quests
    navigator.detailPath = [quest]

    navigator.layout = .tabs

    #expect(navigator.tab == .plan)
    #expect(navigator.paths[.plan] == [.destination(.quests), quest])

    navigator.layout = .sidebar

    #expect(navigator.selection == .quests)
    #expect(navigator.detailPath == [quest])
  }

  @Test("should keep a tab root's details when it moves to the sidebar")
  func carriesRootDetailsToSidebar() {
    let quest = MemoirRoute.quest(.detail(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000002")!))
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .today
    navigator.paths[.today] = [quest]

    navigator.layout = .sidebar

    #expect(navigator.selection == .today)
    #expect(navigator.detailPath == [quest])
  }

  @Test("should clear the sidebar's details when another screen is selected")
  func clearsDetailsOnSelection() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .quests
    navigator.detailPath = [.quest(.detail(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000003")!))]

    navigator.selection = .money

    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should open the first screen and tab the modules show, and place nothing when the first layout arrives")
  func opensAtFirstShownPlace() throws {
    let money = MemoirNavigator(modules: try selection([.money]))
    #expect(money.selection == .money)
    #expect(money.tab == .money)

    let body = MemoirNavigator(modules: try selection([.body]))
    body.layout = .tabs

    #expect(body.tab == .reflect)
    #expect(body.paths[.reflect, default: []].isEmpty)
  }

  @Test("should fall back to the first shown screen when the sidebar's screen is hidden, dropping its details")
  func fallsBackInSidebar() throws {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .quests
    navigator.detailPath = [Self.detail]

    navigator.modules = try selection([.money, .hero])

    #expect(navigator.selection == .money)
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should keep the sidebar's screen and drop only the hidden details above it")
  func keepsShownScreenInSidebar() throws {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .history
    navigator.detailPath = [.reflect(.record("quest")), Self.expense, Self.detail]

    navigator.modules = try selection([.money])

    #expect(navigator.selection == .history)
    #expect(navigator.detailPath == [.reflect(.record("quest")), Self.expense])
  }

  @Test("should move a hidden Today's stack to the tab now holding its screen")
  func movesHiddenTabStack() throws {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .today
    navigator.push(.settings, in: .today)
    navigator.paths[.today, default: []].append(.settings(.about))

    navigator.modules = try selection([.money])

    #expect(navigator.tab == .money)
    #expect(navigator.paths[.money] == [.destination(.settings), .settings(.about)])
    #expect(navigator.paths[.today] == nil)
  }

  @Test("should go back to a tab's root when it is chosen again, keeping other tabs' stacks")
  func popsChosenTabAgain() {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.paths[.money] = [Self.expense]
    navigator.paths[.plan] = [.destination(.quests)]

    navigator.choose(tab: .money)
    #expect(navigator.tab == .money && navigator.paths[.money] == [Self.expense])

    navigator.choose(tab: .money)
    #expect(navigator.paths[.money, default: []].isEmpty)
    #expect(navigator.paths[.plan] == [.destination(.quests)])
  }

  @Test("should ask before a tab chosen again drops unsaved journal text")
  func asksBeforePoppingJournal() {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .reflect
    navigator.push(.journal, in: .reflect)
    navigator.journalDraft.text = "Kept"

    navigator.choose(tab: .reflect)

    #expect(navigator.journalDraft.isLeaveRequested)
    #expect(navigator.paths[.reflect] == [.destination(.journal)])
    navigator.journalDraft.cancelLeave()
    navigator.journalDraft.clear()
  }

  @Test("should keep the receiving tab's stack under a hidden Today's moved stack")
  func keepsReceivingStack() throws {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.paths[.money] = [.money(.budgets)]
    navigator.tab = .today
    navigator.push(.settings, in: .today)

    navigator.modules = try selection([.money])

    #expect(navigator.tab == .money)
    #expect(navigator.paths[.money] == [.money(.budgets), .destination(.settings)])
  }

  @Test("should open the first tab at its root when the hidden tab held only hidden places")
  func fallsBackToFirstTab() throws {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .plan
    navigator.paths[.plan] = [.destination(.quests), Self.detail]
    navigator.paths[.money] = [Self.expense]

    navigator.modules = try selection([.money, .hero])

    #expect(navigator.tab == .money)
    #expect(navigator.paths[.money] == [Self.expense])
    #expect(navigator.paths[.plan] == nil)
  }

  @Test("should keep Reflect's list in place when another device hides one of its screens")
  func keepsListingRoot() throws {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .reflect

    navigator.modules = try selection([.meals, .body, .money])

    #expect(navigator.tab == .reflect)
    #expect(navigator.paths[.reflect, default: []].isEmpty)
  }

  @Test("should keep a log screen pushed on Reflect while its module stays on, and drop it once hidden")
  func keepsLogScreenOnReflect() throws {
    let navigator = MemoirNavigator(layout: .tabs, modules: try selection([.journal, .meals, .money]))
    navigator.tab = .reflect
    navigator.push(.journal, in: .reflect)

    navigator.modules = try selection([.journal, .money])

    #expect(navigator.paths[.reflect] == [.destination(.journal)])

    navigator.modules = try selection([.meals, .money])

    #expect(navigator.tab == .reflect)
    #expect(navigator.paths[.reflect, default: []].isEmpty)
  }

  @Test("should drop a push of a hidden place, so a stale link does nothing")
  func dropsHiddenPush() throws {
    let navigator = MemoirNavigator(layout: .tabs, modules: try selection([.money]))
    navigator.push(.history, in: .money)

    navigator.paths[.money, default: []].append(.destination(.today))
    navigator.paths[.money, default: []].append(Self.detail)
    navigator.paths[.plan] = [.destination(.quests)]

    #expect(navigator.paths[.money] == [.destination(.history)])
    #expect(navigator.paths[.plan] == nil)

    navigator.layout = .sidebar
    navigator.detailPath.append(.hero(.comingBack))

    #expect(navigator.selection == .history)
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should carry a place hidden while in the sidebar over to the tabs at the first shown tab")
  func carriesFallbackToTabs() throws {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .quests

    navigator.modules = try selection([.money, .hero])
    navigator.layout = .tabs

    #expect(navigator.tab == .money)
    #expect(navigator.paths[.money, default: []].isEmpty)
  }

  @Test("should carry Settings moved off a hidden Today back to the sidebar")
  func carriesMovedSettingsToSidebar() throws {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .today
    navigator.push(.settings, in: .today)

    navigator.modules = try selection([.money, .hero])
    navigator.layout = .sidebar

    #expect(navigator.selection == .settings)

    navigator.layout = .tabs

    #expect(navigator.tab == .money)
    #expect(navigator.paths[.money] == [.destination(.settings)])
  }

  @Test("should leave the place alone when the modules are set to the ones it has")
  func ignoresSameModules() {
    let navigator = MemoirNavigator(layout: .tabs)
    navigator.tab = .plan
    navigator.push(.quests, in: .plan)

    navigator.modules = .all

    #expect(navigator.tab == .plan)
    #expect(navigator.paths[.plan] == [.destination(.quests)])
  }

  @Test("should hold a sidebar change until the journal's unsaved text is discarded")
  func holdsASidebarChangeForUnsavedJournalText() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .journal
    navigator.journalDraft.text = "Kept"

    navigator.select(.settings)

    #expect(navigator.selection == .journal && navigator.journalDraft.isLeaveRequested)
    navigator.journalDraft.cancelLeave()
    #expect(navigator.selection == .journal && navigator.journalDraft.text == "Kept")
    navigator.select(.settings)
    navigator.journalDraft.clear()
    navigator.journalDraft.proceedLeave()
    #expect(navigator.selection == .settings && !navigator.journalDraft.isLeaveRequested)
  }

  @Test("should change the sidebar's screen at once when the journal holds no text", arguments: ["", "  \n\t"])
  func changesAtOnceWithoutJournalText(text: String) {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .journal
    navigator.journalDraft.text = text

    navigator.select(.settings)

    #expect(navigator.selection == .settings && !navigator.journalDraft.isLeaveRequested)
  }

  @Test("should change the sidebar's screen at once when another screen is shown, even with journal text kept")
  func changesAtOnceFromAnotherScreen() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .settings
    navigator.journalDraft.text = "Kept"

    navigator.select(.ask)

    #expect(navigator.selection == .ask)
  }

  @Test("should drop a held sidebar change when the modules change, so it cannot run on a later select")
  func dropsAHeldChangeWhenModulesChange() throws {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .journal
    navigator.journalDraft.text = "Kept"
    navigator.select(.settings)

    navigator.modules = try selection([.hero, .quests, .money, .meals, .body])

    #expect(!navigator.journalDraft.isLeaveRequested)
    #expect(navigator.selection != .settings)
    #expect(navigator.journalDraft.text == "Kept")
  }

  @Test("should keep the journal text when the modules hide the journal and the sidebar falls back")
  func keepsTextWhenTheJournalIsHidden() throws {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .journal
    navigator.journalDraft.text = "Kept"

    navigator.modules = try selection([.hero, .quests, .money, .meals, .body])

    #expect(navigator.selection != .journal)
    #expect(navigator.journalDraft.text == "Kept")
  }

  @Test("should let a held sidebar change run only once")
  func runsAHeldChangeOnce() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .journal
    navigator.journalDraft.text = "Kept"
    navigator.select(.settings)

    navigator.journalDraft.proceedLeave()
    navigator.selection = .journal
    navigator.journalDraft.proceedLeave()

    #expect(navigator.selection == .journal)
  }

  @Test("should hold the routes of a sidebar open until the screen's stack takes them")
  func holdsRoutesForTheStack() {
    let navigator = MemoirNavigator(layout: .sidebar)

    navigator.open(.money, pushing: [.money(.newExpense)])

    #expect(navigator.selection == .money)
    #expect(navigator.detailPath.isEmpty)
    #expect(navigator.pendingRoutes == PendingRoutes(destination: .money, routes: [.money(.newExpense)]))

    navigator.consumePendingRoutes(for: .today)

    #expect(navigator.detailPath.isEmpty)

    navigator.consumePendingRoutes(for: .money)

    #expect(navigator.detailPath == [.money(.newExpense)])
    #expect(navigator.pendingRoutes == nil)
  }

  @Test("should end on the routes of the latest open of the same screen")
  func latestOpenWins() {
    let navigator = MemoirNavigator(layout: .sidebar)

    navigator.open(.money, pushing: [.money(.newExpense)])
    navigator.open(.money, pushing: [.money(.budgets), .money(.newBudget)])
    navigator.consumePendingRoutes(for: .money)

    #expect(navigator.detailPath == [.money(.budgets), .money(.newBudget)])

    navigator.open(.money, pushing: [.money(.newExpense)])
    navigator.consumePendingRoutes(for: .money)

    #expect(navigator.detailPath == [.money(.newExpense)])
  }

  @Test("should drop held routes when another screen is opened or the layout changes")
  func dropsHeldRoutes() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.open(.money, pushing: [.money(.newExpense)])

    navigator.open(.history)
    navigator.consumePendingRoutes(for: .money)

    #expect(navigator.selection == .history)
    #expect(navigator.detailPath.isEmpty)

    navigator.open(.money, pushing: [.money(.newExpense)])
    navigator.layout = .tabs
    navigator.layout = .sidebar
    navigator.consumePendingRoutes(for: navigator.selection)

    #expect(navigator.pendingRoutes == nil)
  }

  @Test("should push the add command's routes on its screen", arguments: [MemoirAdd.quest, .expense, .budget, .goal, .subscription])
  func pushesAddRoutes(add: MemoirAdd) {
    let sidebar = MemoirNavigator(layout: .sidebar)
    sidebar.open(add.destination, pushing: add.routes)
    sidebar.consumePendingRoutes(for: add.destination)

    #expect(sidebar.selection == add.destination)
    #expect(sidebar.detailPath == add.routes)

    let tabs = MemoirNavigator(layout: .tabs)
    tabs.open(add.destination, pushing: add.routes)

    #expect(tabs.paths[add.destination.tab]?.suffix(add.routes.count) == add.routes[...])
  }

  @Test("should open the tab holding the screen with the routes above its root")
  func opensWithRoutesInTabs() {
    let navigator = MemoirNavigator(layout: .tabs)
    let route = MemoirRoute.money(.newExpense)

    navigator.open(.money, pushing: [route])

    #expect(navigator.tab == .money)
    #expect(navigator.paths[.money] == [route])

    navigator.open(.quests, pushing: [.quest(.new)])

    #expect(navigator.tab == .plan)
    #expect(navigator.paths[.plan] == [.destination(.quests), .quest(.new)])
  }

  @Test("should open nothing for a screen the modules hide")
  func ignoresAHiddenScreen() throws {
    let navigator = MemoirNavigator(layout: .sidebar, modules: try selection([.quests, .hero]))
    let before = navigator.selection

    navigator.open(.money, pushing: [.money(.newExpense)])

    #expect(navigator.selection == before)
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should open each log choice's form or screen in the tabs", arguments: MemoirLogChoice.allCases)
  func opensLogChoiceInTabs(choice: MemoirLogChoice) {
    let navigator = MemoirNavigator(layout: .tabs)

    navigator.log(choice)

    switch choice {
    case .expense:
      #expect(navigator.tab == .money)
      #expect(navigator.paths[.money] == [.money(.newExpense)])
    case .meal:
      #expect(navigator.tab == .reflect)
      #expect(navigator.paths[.reflect] == [.destination(.meals)])
      #expect(navigator.wantsMealEntry)
    case .journal, .weight, .sideQuest:
      #expect(navigator.tab == .reflect)
      #expect(navigator.paths[.reflect] == [.destination(choice.destination)])
      #expect(!navigator.wantsMealEntry)
    }
  }

  @Test("should open each log choice's form or screen in the sidebar", arguments: MemoirLogChoice.allCases)
  func opensLogChoiceInSidebar(choice: MemoirLogChoice) {
    let navigator = MemoirNavigator(layout: .sidebar)

    navigator.log(choice)
    navigator.consumePendingRoutes(for: choice.destination)

    #expect(navigator.selection == choice.destination)
    #expect(navigator.detailPath == (choice == .expense ? [.money(.newExpense)] : []))
    #expect(navigator.wantsMealEntry == (choice == .meal))
  }

  @Test("should push a route onto the stack showing, in either layout, and nothing the modules hide")
  func pushesOntoTheStackShowing() throws {
    let coffee = ExpensePrefill(amountMinor: 450, currency: CurrencyCode("EUR")!, category: CategoryKey("food")!, merchant: nil, note: "Coffee")
    let prefill = MemoirRoute.money(.newExpenseFrom(coffee))
    let tabs = MemoirNavigator(layout: .tabs)
    tabs.push(prefill)
    #expect(tabs.tab == .today && tabs.paths[.today] == [prefill])

    let sidebar = MemoirNavigator(layout: .sidebar)
    sidebar.selection = .money
    sidebar.push(Self.expense)
    sidebar.push(prefill)
    #expect(sidebar.selection == .money && sidebar.detailPath == [Self.expense, prefill])

    let questsOnly = MemoirNavigator(layout: .tabs, modules: try selection([.quests, .hero]))
    questsOnly.push(prefill)
    #expect(questsOnly.paths[questsOnly.tab, default: []].isEmpty)
  }

  @Test("should hold a command's move while unsaved journal text waits for an answer")
  func holdsACommandForTheJournal() {
    let navigator = MemoirNavigator(layout: .sidebar)
    navigator.selection = .journal
    navigator.journalDraft.text = "Kept"

    navigator.addMeal()

    #expect(navigator.selection == .journal)
    #expect(!navigator.wantsMealEntry)

    navigator.journalDraft.proceedLeave()

    #expect(navigator.selection == .meals)
    #expect(navigator.wantsMealEntry)
  }
}
