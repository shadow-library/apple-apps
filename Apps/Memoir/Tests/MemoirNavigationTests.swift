import Foundation
import MemoirCore
import SwiftUI
import Testing

@testable import Memoir

@Suite("MemoirDestination", TestTimeLimit.quick)
struct MemoirNavigationTests {
  private static let reflect: [MemoirDestination] = [.history, .insights, .weeklyReview, .ask]
  private static let logs: [MemoirDestination] = [.journal, .meals, .weight, .bodyAndHealth, .sideQuests]

  /// Every selection `ModuleSelection` accepts.
  private static let selections: [ModuleSelection] = (0..<(1 << MemoirModule.allCases.count)).compactMap { mask in
    let modules = MemoirModule.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
    return try? ModuleSelection(Set(modules))
  }

  private static func sectionDestinations(_ section: MemoirSection) -> [MemoirDestination] {
    MemoirDestination.allCases.filter { $0.section == section }
  }

  private func map(_ modules: Set<MemoirModule>) throws -> MemoirNavigationMap {
    MemoirNavigationMap(try ModuleSelection(modules))
  }

  @Test("should group the sidebar as the reference does: Day, Capture, Reflect, then Hero and Settings")
  func groupsSidebar() {
    #expect(MemoirSection.allCases == [.day, .capture, .reflect, .footer])
    #expect(MemoirNavigationMap.all.sections == MemoirSection.allCases)
    #expect(MemoirNavigationMap.all.destinations(in: .day) == [.today, .planningBoard, .quests])
    #expect(MemoirNavigationMap.all.destinations(in: .capture) == [.journal, .meals, .weight, .bodyAndHealth, .sideQuests, .money])
    #expect(MemoirNavigationMap.all.destinations(in: .reflect) == Self.reflect)
    #expect(MemoirNavigationMap.all.destinations(in: .footer) == [.hero, .settings])
    #expect(MemoirSection.footer.title == nil)
  }

  @Test("should list every destination in exactly one sidebar section")
  func coversEveryDestinationOnce() {
    let listed = MemoirSection.allCases.flatMap(Self.sectionDestinations)
    #expect(listed.count == MemoirDestination.allCases.count)
    #expect(Set(listed) == Set(MemoirDestination.allCases))
  }

  @Test("should order the iPhone tabs Today, Plan, Money, Reflect, Hero with their roots")
  func ordersTabs() {
    #expect(MemoirTab.allCases == [.today, .plan, .money, .reflect, .hero])
    #expect(MemoirNavigationMap.all.tabs == MemoirTab.allCases)
    #expect(MemoirNavigationMap.all.showsTabBar)
    #expect(MemoirTab.allCases.map(MemoirNavigationMap.all.root) == [.today, .planningBoard, .money, nil, .hero])
  }

  @Test("should put Settings on every tab's toolbar and Quests before it on Plan's")
  func buildsToolbars() {
    let map = MemoirNavigationMap.all
    #expect(map.toolbar(of: .today) == [.settings])
    #expect(map.toolbar(of: .plan) == [.quests, .settings])
    #expect(map.toolbar(of: .money) == [.settings])
    #expect(map.toolbar(of: .reflect) == [.settings])
    #expect(map.toolbar(of: .hero) == [.settings])
  }

  @Test("should list the reviews, then the logs, at Reflect's root")
  func listsReflectHub() {
    let map = MemoirNavigationMap.all
    #expect(map.hubSections == [.review, .logs])
    #expect(map.listed(in: .review) == Self.reflect)
    #expect(map.listed(in: .logs) == Self.logs)
    #expect(map.listed(in: .reflect) == Self.reflect + Self.logs)
    for tab in [MemoirTab.today, .plan, .money, .hero] { #expect(map.listed(in: tab).isEmpty) }
  }

  @Test("should show the reference's labels")
  func showsReferenceLabels() {
    let titles = MemoirDestination.allCases.map { String(localized: $0.title) }
    #expect(
      titles == [
        "Today", "Planning Board", "Quests", "Journal", "Meals", "Weight", "Body & Health", "Side Quests", "Money", "History", "Insights", "Weekly Review", "Ask", "Hero",
        "Settings",
      ])
    #expect(MemoirTab.allCases.map { String(localized: $0.title) } == ["Today", "Plan", "Money", "Reflect", "Hero"])
    #expect(MemoirSection.allCases.compactMap { $0.title.map { String(localized: $0) } } == ["Day", "Capture", "Reflect"])
    #expect(MemoirHubSection.allCases.map { String(localized: $0.title) } == ["Review", "Logs"])
    #expect(MemoirLogChoice.allCases.map { String(localized: $0.title) } == ["Expense", "Journal entry", "Meal", "Weight", "Side quest"])
  }

  @Test("should map a size class to the tab bar only when compact")
  func mapsLayout() {
    #expect(MemoirLayout(sizeClass: .compact) == .tabs)
    #expect(MemoirLayout(sizeClass: .regular) == .sidebar)
    #expect(MemoirLayout(sizeClass: nil) == .sidebar)
  }

  @Test("should show Money and Reflect for Money alone, with Settings on both toolbars")
  func showsMoneyOnly() throws {
    let map = try map([.money])

    #expect(map.destinations == [.money] + Self.reflect + [.settings])
    #expect(map.sections == [.capture, .reflect, .footer])
    #expect(map.tabs == [.money, .reflect])
    #expect(map.showsTabBar)
    #expect(map.root(of: .money) == .money)
    #expect(map.toolbar(of: .money) == [.settings])
    #expect(map.toolbar(of: .reflect) == [.settings])
    #expect(map.hubSections == [.review])
    #expect(map.listed(in: .reflect) == Self.reflect)
    #expect(map.tab(of: .settings) == .money)
    #expect(map.firstDestination == .money)
    #expect(map.logChoices == [.expense])
  }

  @Test("should show Reflect alone, without a tab bar, for a lone capture module, without Weekly Review", arguments: [MemoirModule.journal, .meals])
  func showsOneCaptureScreen(module: MemoirModule) throws {
    let map = try map([module])
    let screen: MemoirDestination = module == .journal ? .journal : .meals

    #expect(map.tabs == [.reflect])
    #expect(!map.showsTabBar)
    #expect(map.root(of: .reflect) == nil)
    #expect(map.listed(in: .review) == [.history, .insights, .ask])
    #expect(map.listed(in: .logs) == [screen])
    #expect(map.toolbar(of: .reflect) == [.settings])
    #expect(map.tab(of: .settings) == .reflect)
    #expect(!map.shows(.weeklyReview))
    #expect(map.sections == [.capture, .reflect, .footer])
    #expect(map.logChoices == [module == .journal ? .journal : .meal])
  }

  @Test("should list Weight and Body & health under Reflect's logs for Body alone")
  func showsBodyOnly() throws {
    let map = try map([.body])

    #expect(map.tabs == [.reflect])
    #expect(map.listed(in: .logs) == [.weight, .bodyAndHealth])
    #expect(map.toolbar(of: .reflect) == [.settings])
    #expect(map.logChoices == [.weight])
  }

  @Test("should keep Today, Plan, Reflect and Hero for quests alone, with Side quests under Reflect's logs and no Money")
  func showsQuestsOnly() throws {
    let map = try map([.quests, .hero])

    #expect(map.tabs == [.today, .plan, .reflect, .hero])
    #expect(map.listed(in: .logs) == [.sideQuests])
    #expect(map.listed(in: .review) == Self.reflect)
    #expect(map.toolbar(of: .today) == [.settings])
    #expect(map.toolbar(of: .plan) == [.quests, .settings])
    #expect(!map.shows(.money) && !map.shows(.journal) && !map.shows(.weight))
    #expect(map.sections == MemoirSection.allCases)
    #expect(map.logChoices == [.sideQuest])
  }

  @Test("should reach Settings from Money's toolbar and the reviews from Reflect when Money and Hero show without quests")
  func showsMoneyAndHero() throws {
    let map = try map([.money, .hero])

    #expect(map.tabs == [.money, .reflect, .hero])
    #expect(map.showsTabBar)
    #expect(!map.shows(.today) && !map.shows(.planningBoard) && !map.shows(.quests) && !map.shows(.sideQuests))
    #expect(map.toolbar(of: .money) == [.settings])
    #expect(map.toolbar(of: .hero) == [.settings])
    #expect(map.tab(of: .settings) == .money)
    for destination in Self.reflect { #expect(map.tab(of: destination) == .reflect) }
    #expect(map.destinations(in: .footer) == [.hero, .settings])
  }

  @Test("should offer every log choice with every module on, in the sheet's order")
  func offersEveryLogChoice() {
    #expect(MemoirNavigationMap.all.logChoices == MemoirLogChoice.allCases)
    #expect(MemoirLogChoice.allCases.map(\.destination) == [.money, .journal, .meals, .weight, .sideQuests])
    #expect(MemoirLogChoice.allCases.map(\.add) == [.expense, nil, .meal, nil, nil])
  }

  @Test("should reach every shown destination but Settings from exactly one tab, Settings from every tab, and no hidden one, for every valid selection")
  func reachesShownDestinationsOnce() {
    #expect(Self.selections.count > 1)
    for selection in Self.selections {
      let map = MemoirNavigationMap(selection)
      let reached = map.tabs.flatMap { tab in (map.root(of: tab).map { [$0] } ?? []) + map.listed(in: tab) + map.toolbar(of: tab).filter { $0 != .settings } }
      #expect(reached.count == map.destinations.count - 1, "\(selection.modules)")
      #expect(Set(reached + [.settings]) == Set(map.destinations), "\(selection.modules)")
      #expect(map.tabs.allSatisfy { map.toolbar(of: $0).last == .settings }, "\(selection.modules)")
      #expect(map.shows(tab: .reflect) && map.shows(.settings) && map.shows(.history) && map.shows(.insights) && map.shows(.ask))
      #expect(!map.logChoices.isEmpty, "\(selection.modules)")
      for destination in map.destinations { #expect(map.shows(tab: map.tab(of: destination))) }
    }
  }

  @Test("should list in the sidebar only the shown destinations, in its order, without an empty section, for every valid selection")
  func listsShownSections() {
    for selection in Self.selections {
      let map = MemoirNavigationMap(selection)
      let listed = map.sections.flatMap(map.destinations(in:))
      #expect(listed == MemoirSection.allCases.flatMap(Self.sectionDestinations).filter(map.shows))
      #expect(map.sections.allSatisfy { !map.destinations(in: $0).isEmpty })
      #expect(map.firstDestination == listed.first)
    }
  }

  @Test("should show Weekly Review with quests or money only")
  func showsWeeklyReview() throws {
    #expect(try map([.money]).shows(.weeklyReview))
    #expect(try map([.quests, .hero]).shows(.weeklyReview))
    #expect(try !map([.journal, .meals, .body]).shows(.weeklyReview))
  }

  @Test("should hide an area's details with its module and keep Settings' always")
  func gatesRoutes() throws {
    let money = try map([.money])
    let id = UUID(uuidString: "0190f3a0-0000-7000-8000-000000000010")!

    #expect(money.shows(.money(.expense(id))))
    #expect(!money.shows(.quest(.detail(id))))
    #expect(!money.shows(.hero(.comingBack)))
    #expect(!money.shows(.destination(.today)))
    #expect(money.shows(.settings(.about)))
    #expect(money.shows(.reflect(.record("expense"))))
    #expect(try !map([.journal]).shows(.money(.subscriptions)))
    #expect(try map([.money, .hero]).shows(.hero(.comingBack)))
  }

  @Test("should keep a path up to its first hidden place")
  func keepsPathUpToHiddenPlace() throws {
    let money = try map([.money])
    let id = UUID(uuidString: "0190f3a0-0000-7000-8000-000000000011")!

    #expect(money.kept([.destination(.history), .money(.expense(id)), .destination(.quests), .settings(.about)]) == [.destination(.history), .money(.expense(id))])
    #expect(money.stack([.destination(.money), .money(.expense(id))], in: .money) == [.money(.expense(id))])
  }
}
