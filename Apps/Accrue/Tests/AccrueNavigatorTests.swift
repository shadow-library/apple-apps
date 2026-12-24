import AccrueCore
import Foundation
import Testing

@testable import Accrue

@MainActor
@Suite("AccrueNavigator", TestTimeLimit.quick)
struct AccrueNavigatorTests {
  private static let expense = AccrueRoute.money(.expense(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000005")!))
  private static let goal = AccrueRoute.money(.goal(UUID(uuidString: "0190f3a0-0000-7000-8000-000000000006")!))

  @Test("should open the tab holding the sidebar's screen with that screen pushed", arguments: [AccrueDestination.settings, .ask, .categories, .presets])
  func carriesPushedScreenToTabs(destination: AccrueDestination) {
    let navigator = AccrueNavigator(layout: .sidebar)
    navigator.selection = destination

    navigator.layout = .tabs

    #expect(navigator.tab == destination.tab)
    #expect(navigator.paths[destination.tab] == [.destination(destination)])
  }

  @Test("should open a tab at its root when the sidebar shows that root", arguments: AccrueTab.allCases)
  func carriesRootToTabs(tab: AccrueTab) {
    let navigator = AccrueNavigator(layout: .sidebar)
    navigator.selection = tab.root
    navigator.paths[tab] = [.destination(.settings)]

    navigator.layout = .tabs

    #expect(navigator.tab == tab)
    #expect(navigator.paths[tab] == [])
  }

  @Test("should show the topmost screen of the tab's stack in the sidebar, with the details above it")
  func carriesStackTopToSidebar() {
    let navigator = AccrueNavigator(layout: .tabs)
    navigator.tab = .expenses
    navigator.push(.destination(.categories))
    navigator.push(.destination(.presets))
    navigator.push(.money(.newPreset))

    navigator.layout = .sidebar

    #expect(navigator.selection == .presets)
    #expect(navigator.detailPath == [.money(.newPreset)])
  }

  @Test("should show the tab's root in the sidebar, with its details, when no other screen is pushed", arguments: AccrueTab.allCases)
  func carriesTabRootToSidebar(tab: AccrueTab) {
    let navigator = AccrueNavigator(layout: .tabs)
    navigator.tab = tab
    navigator.paths[tab] = [Self.expense]

    navigator.layout = .sidebar

    #expect(navigator.selection == tab.root)
    #expect(navigator.detailPath == [Self.expense])
  }

  @Test("should keep every screen and its details through a round trip of layouts", arguments: AccrueDestination.allCases)
  func keepsPlaceThroughRoundTrip(destination: AccrueDestination) {
    let navigator = AccrueNavigator(layout: .sidebar)
    navigator.selection = destination
    navigator.detailPath = [Self.goal]

    navigator.layout = .tabs
    #expect(navigator.tab == destination.tab)
    navigator.layout = .sidebar

    #expect(navigator.selection == destination)
    #expect(navigator.detailPath == [Self.goal])
  }

  @Test("should leave the place alone when the layout is set to the one it has")
  func ignoresSameLayout() {
    let navigator = AccrueNavigator(layout: .tabs)
    navigator.tab = .expenses
    navigator.push(.destination(.categories))
    navigator.selection = .savings

    navigator.layout = .tabs

    #expect(navigator.tab == .expenses)
    #expect(navigator.paths[.expenses] == [.destination(.categories)])
  }

  @Test("should open at the overview, and place nothing when the first layout arrives", arguments: [AccrueLayout.tabs, .sidebar])
  func opensAtTheOverview(layout: AccrueLayout) {
    let navigator = AccrueNavigator()
    navigator.layout = layout

    #expect(navigator.tab == .overview && navigator.selection == .overview)
    #expect(navigator.paths.isEmpty && navigator.detailPath.isEmpty)
  }

  @Test("should clear the sidebar's details when another screen is selected, and keep them when the same one is")
  func clearsDetailsOnSelection() {
    let navigator = AccrueNavigator(layout: .sidebar)
    navigator.selection = .expenses
    navigator.detailPath = [Self.expense]

    navigator.selection = .expenses
    #expect(navigator.detailPath == [Self.expense])

    navigator.selection = .savings
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should go back to a tab's root when it is chosen again, keeping other tabs' stacks")
  func popsChosenTabAgain() {
    let navigator = AccrueNavigator(layout: .tabs)
    navigator.paths[.savings] = [Self.goal]
    navigator.paths[.expenses] = [.destination(.presets)]

    navigator.choose(tab: .savings)
    #expect(navigator.tab == .savings && navigator.paths[.savings] == [Self.goal])

    navigator.choose(tab: .savings)
    #expect(navigator.paths[.savings, default: []].isEmpty)
    #expect(navigator.paths[.expenses] == [.destination(.presets)])
  }

  @Test("should offer quick add only at the root of the tab on screen, whatever the other tabs hold")
  func offersQuickAddAtTheRoot() {
    let navigator = AccrueNavigator(layout: .tabs)
    for tab in AccrueTab.allCases {
      navigator.choose(tab: tab)
      #expect(navigator.isAtTabRoot, "\(tab) at its root")
      navigator.push(.money(.newExpense))
      #expect(!navigator.isAtTabRoot, "\(tab) with a screen pushed")
    }

    navigator.choose(tab: .budgets)
    #expect(!navigator.isAtTabRoot, "the stack left behind is still there")
    navigator.choose(tab: .budgets)
    #expect(navigator.isAtTabRoot)
    #expect(navigator.paths[.savings] == [.money(.newExpense)])
  }

  @Test("should open a destination in its tab with its details, dropping what the tab held")
  func opensInTabs() {
    let navigator = AccrueNavigator(layout: .tabs)
    navigator.paths[.expenses] = [Self.expense]

    navigator.open(.presets, pushing: [.money(.newPreset)])
    #expect(navigator.tab == .expenses)
    #expect(navigator.paths[.expenses] == [.destination(.presets), .money(.newPreset)])

    navigator.open(.expenses)
    #expect(navigator.paths[.expenses] == [])
    #expect(navigator.pendingRoutes == nil)
  }

  @Test("should hold the sidebar's details until their screen shows, then push them once")
  func holdsDetailsInTheSidebar() {
    let navigator = AccrueNavigator(layout: .sidebar)

    navigator.open(.savings, pushing: [Self.goal])

    #expect(navigator.selection == .savings && navigator.detailPath.isEmpty)
    #expect(navigator.pendingRoutes == PendingRoutes(destination: .savings, routes: [Self.goal]))
    navigator.consumePendingRoutes(for: .overview)
    #expect(navigator.detailPath.isEmpty, "another screen's root does not take them")

    navigator.consumePendingRoutes(for: .savings)
    #expect(navigator.detailPath == [Self.goal] && navigator.pendingRoutes == nil)
    navigator.detailPath = []
    navigator.consumePendingRoutes(for: .savings)
    #expect(navigator.detailPath.isEmpty)
  }

  @Test("should drop held details once the owner is elsewhere or the layout changes")
  func dropsStalePendingRoutes() {
    let navigator = AccrueNavigator(layout: .sidebar)
    navigator.open(.savings, pushing: [Self.goal])
    navigator.selection = .budgets
    navigator.consumePendingRoutes(for: .savings)
    #expect(navigator.detailPath.isEmpty)

    navigator.open(.savings, pushing: [Self.goal])
    navigator.layout = .tabs
    #expect(navigator.pendingRoutes == nil)

    navigator.layout = .sidebar
    navigator.open(.savings, pushing: [Self.goal])
    navigator.open(.budgets)
    #expect(navigator.pendingRoutes == nil)
  }

  @Test("should open each add's form over the screen that lists what it adds", arguments: AccrueAdd.allCases)
  func opensAnAdd(add: AccrueAdd) {
    let tabs = AccrueNavigator(layout: .tabs)
    tabs.add(add)
    #expect(tabs.tab.root == add.destination)
    #expect(tabs.paths[tabs.tab] == [.money(add.route)])

    let sidebar = AccrueNavigator(layout: .sidebar)
    sidebar.add(add)
    sidebar.consumePendingRoutes(for: add.destination)
    #expect(sidebar.selection == add.destination)
    #expect(sidebar.detailPath == [.money(add.route)])
  }

  @Test("should push onto the tab on screen in tabs and onto the details in the sidebar")
  func pushesWhereTheOwnerIs() {
    let navigator = AccrueNavigator(layout: .tabs)
    navigator.tab = .budgets
    navigator.push(Self.expense)
    #expect(navigator.paths[.budgets] == [Self.expense] && navigator.detailPath.isEmpty)

    navigator.layout = .sidebar
    navigator.push(Self.goal)
    #expect(navigator.detailPath == [Self.expense, Self.goal])
    #expect(navigator.paths[.budgets] == [Self.expense])
  }

  @Test("should hold a move away from a form with unsaved changes until it is discarded, in the sidebar and in the menus")
  func holdsAMoveFromAnUnsavedForm() {
    let navigator = AccrueNavigator(layout: .sidebar)
    let form = UUID()
    navigator.detailPath = [Self.expense]
    navigator.setUnsaved(true, form: form)

    navigator.select(.budgets)
    #expect(navigator.selection == .overview && navigator.detailPath == [Self.expense])
    #expect(navigator.leaveRequests == 1)

    #expect(navigator.leaveForm())
    #expect(navigator.selection == .budgets && navigator.detailPath.isEmpty)

    navigator.detailPath = [Self.goal]
    navigator.setUnsaved(true, form: form)
    navigator.add(.expense)
    #expect(navigator.selection == .budgets && navigator.leaveRequests == 2)
    navigator.dropHeldMove()
    #expect(!navigator.leaveForm(), "the owner stayed, so discarding later only closes the form")
    #expect(navigator.selection == .budgets)
  }

  @Test("should move at once when the form has no changes, or another form reports it has none")
  func movesFromACleanForm() {
    let navigator = AccrueNavigator(layout: .sidebar)
    let form = UUID()
    navigator.detailPath = [Self.expense]
    navigator.setUnsaved(true, form: form)
    navigator.setUnsaved(false, form: UUID())
    navigator.select(.budgets)
    #expect(navigator.selection == .overview, "only the form itself can say it has none")

    navigator.setUnsaved(false, form: form)
    navigator.select(.savings)
    #expect(navigator.selection == .savings)
  }

  @Test("should cancel what a section observes once the section is gone, and count only the latest run")
  func stopsASectionsRuns() async throws {
    var section: SectionRuns? = SectionRuns()
    let probe = RunProbe()
    section?.start(UUID()) { await probe.run() }
    try await TestClock.until("the run") { probe.isRunning }
    section = nil
    try await TestClock.until("the end of the run") { !probe.isRunning }

    var runs = LatestRun()
    let first = runs.begin()
    let second = runs.begin()
    #expect(!runs.isLatest(first) && runs.isLatest(second))
  }
}

@MainActor
private final class RunProbe {
  private(set) var isRunning = false

  func run() async {
    isRunning = true
    try? await Task.sleep(for: .seconds(60))
    isRunning = false
  }
}
