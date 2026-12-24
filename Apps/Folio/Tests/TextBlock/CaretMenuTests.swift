import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("Menus at the caret", TestTimeLimit.quick)
@MainActor
struct CaretMenuTests {
  private let locale = Locale(identifier: "en_US")
  private func day(_ text: String) throws -> CivilDate { try #require(CivilDate(text)) }

  /// Pages as a workspace finds them, those made last first.
  private func pages(_ titles: [String], for query: String = "") async throws -> [QuickOpenMatch] {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    for title in titles { _ = try await PageWrites(workspace).createPage(PageDraft(title: title)) }
    return try await workspace.read { reads in try QuickOpen.load(in: reads) }.matches(for: query)
  }

  // Blocks

  @Test func shouldHaveWordsAndASignForEveryCommand() {
    for command in SlashCommand.all {
      let look = SlashCommandLook(command.id)
      #expect(look != nil, "\(command.id)")
      #expect(look?.systemImage.isEmpty == false)
    }
  }

  @Test func shouldHaveWordsForEveryKindInTheBars() { #expect(BlockKindChoice.allCases.allSatisfy { $0.look != nil }) }

  @Test func shouldShowBlocksInGroupsUntilSomethingIsTyped() {
    let all = CaretMenuItems.commands("", isTemplate: false, locale: locale)
    #expect(all.count > 1)
    #expect(all.allSatisfy { $0.title != nil && !$0.items.isEmpty })
    let found = CaretMenuItems.commands("heading 2", isTemplate: false, locale: locale)
    #expect(found.count == 1)
    #expect(found.first?.items.first?.id == "heading_2")
    #expect(CaretMenuItems.commands("zzzz", isTemplate: false, locale: locale).isEmpty)
  }

  @Test func shouldOfferAConditionOnlyInATemplate() {
    func offers(_ isTemplate: Bool) -> Bool {
      CaretMenuItems.commands("", isTemplate: isTemplate, locale: locale).flatMap(\.items).contains { item in
        if case .command(let command) = item.action { command.action == .ask(.condition) } else { false }
      }
    }
    #expect(offers(true))
    #expect(!offers(false))
  }

  // Mentions

  @Test func shouldOfferNearDaysAndPages() async throws {
    let today = try day("2026-03-09")
    let sections = CaretMenuItems.mentions("", pages: try await pages(["Plan", ""]), today: today, offersDates: true, locale: locale)
    #expect(sections.map(\.id) == ["dates", "pages"])
    #expect(sections[0].items.map(\.id) == ["date.today", "date.tomorrow", "date.pick"])
    #expect(Set(sections[1].items.map(\.title)) == ["Plan", "Untitled"])
  }

  @Test func shouldReadADateThatIsTyped() throws {
    let today = try day("2026-03-09")
    let sections = CaretMenuItems.mentions("april 2", pages: [], today: today, offersDates: true, locale: locale)
    #expect(sections.first?.items.map(\.action) == [.mention(.date(DateValue(try day("2026-04-02"))), label: "Apr 2, 2026")])
    let near = CaretMenuItems.mentions("tod", pages: [], today: today, offersDates: true, locale: locale)
    #expect(near.first?.items.first?.id == "date.today")
  }

  @Test func shouldOfferANewPageForANameThatNoneHas() async throws {
    let today = try day("2026-03-09")
    let some = CaretMenuItems.mentions("Plans", pages: try await pages(["Plans for May"], for: "Plans"), today: today, offersDates: false, locale: locale)
    #expect(some.last?.items.map(\.action) == [.createPage("Plans")])
    let same = CaretMenuItems.mentions("plan", pages: try await pages(["Plan"], for: "plan"), today: today, offersDates: false, locale: locale)
    #expect(same.map(\.id) == ["pages"])
  }

  // The chosen line

  @Test func shouldChooseTheFirstLineAndKeepWhatTheOwnerChose() throws {
    let today = try day("2026-03-09")
    var highlight = CaretMenuHighlight()
    let sections = CaretMenuItems.mentions("", pages: [], today: today, offersDates: true, locale: locale)
    highlight.offer(sections, choosesNewPage: false, keeping: false)
    #expect(highlight.id == "date.today")
    highlight.move(by: 1)
    highlight.offer(sections, choosesNewPage: false, keeping: true)
    #expect(highlight.id == "date.tomorrow")
    highlight.move(by: -2)
    #expect(highlight.id == "date.pick")
    highlight.point(at: "gone")
    #expect(highlight.id == "date.pick")
  }

  @Test func shouldChooseANewPageOnlyAfterTwoBrackets() throws {
    let sections = CaretMenuItems.mentions("Plans", pages: [], today: try day("2026-03-09"), offersDates: false, locale: locale)
    var highlight = CaretMenuHighlight()
    highlight.offer(sections, choosesNewPage: false, keeping: false)
    #expect(highlight.id == nil)
    highlight.move(by: 1)
    #expect(highlight.id == "create")
    highlight.offer(sections, choosesNewPage: true, keeping: false)
    #expect(highlight.id == "create")
  }

  @Test func shouldLookThroughThePagesOfAWorkspace() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Meeting Notes")).page
    let menu = CaretMenu(.pageLink, range: 0..<2, query: "", page: nil, workspace: workspace, today: try day("2026-03-09"))
    let changes = Counter()
    menu.changed = { changes.count += 1 }
    menu.search("meet", range: 0..<6)
    let start = ContinuousClock.now
    while menu.highlighted?.action != .mention(.page(page), label: "Meeting Notes"), start.duration(to: .now) < .seconds(10) { try await Task.sleep(for: .milliseconds(10)) }
    #expect(menu.highlighted?.action == .mention(.page(page), label: "Meeting Notes"))
    #expect(changes.count > 0)
    #expect(menu.answers(.enter))
    #expect(!menu.answers(.left))
  }

  @MainActor
  private final class Counter {
    var count = 0
  }
}
