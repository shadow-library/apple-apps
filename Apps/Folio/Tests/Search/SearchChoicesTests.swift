import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI
import Testing

@testable import Folio

@Suite("Search choices", TestTimeLimit.quick)
struct SearchChoicesTests {
  @Test func shouldCountTodayAmongTheDays() throws {
    let today = try #require(CivilDate("2026-03-09"))
    let zone = try #require(TimeZone(identifier: "America/New_York"))
    let midnight = Int64(today.date(in: zone).timeIntervalSince1970 * 1000)
    #expect(SearchChoices.Age.any.start(today: today, in: zone) == nil)
    #expect(SearchChoices.Age.today.start(today: today, in: zone) == midnight)
    // The clocks went forward on the eighth, so the week is an hour short.
    #expect(SearchChoices.Age.week.start(today: today, in: zone) == midnight - (6 * 24 - 1) * 3_600_000)
  }

  @Test func shouldAskOnlyForWhatIsSet() throws {
    let today = try #require(CivilDate("2026-03-09"))
    var choices = SearchChoices()
    #expect(!choices.hasFilters && choices.query(" ", tags: [], today: today, in: .gmt).isEmpty)
    let work = TagID.new()
    choices.toggle(tag: work)
    choices.titlesOnly = true
    let query = choices.query("plan", tags: ["Work"], today: today, in: .gmt)
    #expect(choices.hasFilters && query.filters.tags == ["Work"] && query.filters.titlesOnly && query.filters.trash == .without)
    choices.toggle(tag: work)
    #expect(choices.tags.isEmpty)
    choices.clearFilters()
    #expect(!choices.hasFilters)
  }

  @Test func shouldTakeEveryKindAtOnceForNoKind() throws {
    let today = try #require(CivilDate("2026-03-09"))
    var choices = SearchChoices()
    for type in SearchType.allCases { choices.toggle(type) }
    #expect(choices.query("plan", tags: [], today: today, in: .gmt).filters.types.isEmpty)
    choices.toggle(.database)
    #expect(!choices.types.contains(.database) && choices.types.count == SearchType.allCases.count - 1)
  }

  @Test func shouldFollowATagThatIsRenamedAndLetGoOfOneThatIsGone() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let writes = TagWrites(workspace)
    let (work, home) = (try await writes.create("Work"), try await writes.create("Home"))
    var choices = SearchChoices()
    choices.toggle(tag: work)
    choices.toggle(tag: home)
    try await writes.rename(work, to: "Office")
    var list = try await workspace.read { reads in try TagList.load(in: reads) }
    #expect(choices.chosenTags(in: list).map(\.name) == ["Office", "Home"])
    try await writes.merge(home, into: work)
    list = try await workspace.read { reads in try TagList.load(in: reads) }
    choices.forgetTags(missingFrom: list)
    #expect(choices.tags == [work])
  }

  @Test func shouldOpenAPageInsideATemplateAsItself() async throws {
    let workspace = FolioWorkspace(try FolioStore.openInMemory())
    let template = try await TemplateWrites(workspace).create(.page, named: "Trip")
    let packing = try await PageWrites(workspace).createPage(PageDraft(title: "Packing"), in: .page(template.root)).page
    let block = Block(.paragraph, "Passport")
    for page in [template.root, packing] {
      let saver = EditorSaver(workspace)
      var editor = try await saver.open(page)
      _ = editor.insert([BlockBranch(page == packing ? block : Block(.paragraph, "Passport office"))], at: BlockPosition(index: 0))
      _ = try await saver.save(try #require(editor.beginCommit()))
    }
    var choices = SearchChoices()
    choices.includesTemplates = true
    let query = choices.query("passport", tags: [], today: try #require(CivilDate("2026-03-09")), in: .gmt)
    let hits = try await WorkspaceSearch(workspace).search(query).hits
    let (root, inner) = (try #require(hits.first { $0.id == template.root }), try #require(hits.first { $0.id == packing }))
    #expect(root.destination == .template(template.id) && inner.destination == .page(packing))
    #expect(SearchTarget.all(in: [inner]).compactMap(\.focus) == [FolioNavigator.BlockFocus(page: packing, block: block.id)])
    #expect(SearchTarget.all(in: [root]).compactMap(\.focus).map(\.page) == [template.root])
  }

  @Test func shouldPutATipAfterWhatIsTyped() {
    #expect(SearchTip.tag.added(to: "") == "tag:")
    #expect(SearchTip.title.added(to: "plan") == "plan in:title ")
    #expect(SearchTip.without.added(to: "plan ") == "plan -")
  }

  @Test func shouldKeepTheLastSearchesOnceEach() {
    #expect(RecentSearches.adding("  ", to: ["plan"]) == ["plan"])
    #expect(RecentSearches.adding(" Café", to: ["plan", "cafe"]) == ["Café", "plan"])
    let many = (0..<RecentSearches.limit).map(String.init)
    #expect(RecentSearches.adding("new", to: many) == ["new"] + many.dropLast())
  }

  @Test func shouldNotKeepOrRepeatAWholePastedText() {
    let text = String(repeating: "word\n", count: 10_000)
    let kept = RecentSearches.adding(text, to: [])
    #expect(kept.count == 1 && kept[0].count <= SearchQuery.maximumLength)
    #expect(RecentSearches.adding(text, to: kept) == kept)
    #expect(SearchWords.short(text).hasPrefix("word word") && SearchWords.short(text).count <= 81 && SearchWords.short(text).hasSuffix("\u{2026}"))
    #expect(SearchWords.short(" two\n words ") == "two words")
  }

  @Test func shouldMarkWhatWasFoundAndNothingOutsideTheText() {
    let marked = MatchText.attributed("Plan 🚀 plans", [5..<7, 8..<12, 10..<40])
    let words = marked.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(marked[$0.range].characters) }
    #expect(words.joined() == "🚀plans")
    #expect(String(marked.characters) == "Plan 🚀 plans")
  }

  @Test func shouldKeepSearchIdsUnderTheirArea() {
    let fixed = SearchAccessibilityID.fixed
    #expect(fixed.allSatisfy { $0.hasPrefix("folio.search.") && $0.split(separator: ".").count >= 4 })
    #expect(Set(fixed).count == fixed.count)
  }
}
