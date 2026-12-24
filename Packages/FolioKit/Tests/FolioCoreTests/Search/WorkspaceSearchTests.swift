import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("WorkspaceSearch", TestTimeLimit.standard)
struct WorkspaceSearchTests {
  private static func search(_ desk: TestDesk, _ text: String, in scope: SearchScope = .workspace) async throws -> [String] {
    try await WorkspaceSearch(desk.workspace).search(SearchQuery(text), in: scope).hits.map(\.page.title)
  }

  private static func paragraph(_ text: String) -> BlockBranch { BlockBranch(Block(.paragraph, RichText(text))) }

  @Test func shouldFindAllWordsAnywhereOnOnePage() async throws {
    let desk = try TestDesk()
    let trip = try await desk.pages.createPage(
      PageDraft(title: "Trip", summary: "Summer in Lisbon", blocks: [Self.paragraph("Book the hotel"), Self.paragraph("Pack the camera")])
    ).page
    _ = try await desk.pages.createPage(PageDraft(title: "Hotel", blocks: [Self.paragraph("Another town")]))
    #expect(try await Self.search(desk, "camera hotel") == ["Trip"])
    #expect(try await Self.search(desk, "hotel") == ["Hotel", "Trip"], "a title comes first")
    #expect(try await Self.search(desk, "\"the hotel\"") == ["Trip"])
    #expect(try await Self.search(desk, "hotel -camera") == ["Hotel"])
    #expect(try await Self.search(desk, "ho -camera") == ["Hotel"])
    #expect(try await Self.search(desk, "hotel -an") == ["Trip"])
    #expect(try await Self.search(desk, "trip lisbon AMERA") == ["Trip"])
    #expect(try await Self.search(desk, "hotel nowhere").isEmpty)
    #expect(try await Self.search(desk, "hotel in:title") == ["Hotel"])
    let hit = try #require(try await WorkspaceSearch(desk.workspace).search(SearchQuery("lisbon camera")).hits.first)
    let body = try await desk.blocks(of: trip)
    #expect(Set(hit.matches.map(\.place)) == [.summary, .block(body.roots[1])])
    #expect(hit.matches.first { $0.place == .block(body.roots[1]) }?.snippet == TextSnippet("Pack the camera", matches: [9..<15]))
  }

  @Test func shouldFindShortWordsAndAnyScript() async throws {
    let desk = try TestDesk()
    for title in [
      "Ok go", "\u{D55C}\u{AD6D} \u{C5EC}\u{D589}", "\u{65E5}\u{672C}\u{8A9E}\u{306E}\u{672C}", "Caf\u{E9} cr\u{E8}me", "\u{41F}\u{440}\u{438}\u{432}\u{435}\u{442}",
      "\u{1F680} launch",
    ] {
      _ = try await desk.make(title)
    }
    #expect(try await Self.search(desk, "GO") == ["Ok go"])
    #expect(try await Self.search(desk, "\u{D55C}\u{AD6D}") == ["\u{D55C}\u{AD6D} \u{C5EC}\u{D589}"])
    #expect(try await Self.search(desk, "\u{D55C}\u{AD6D} \u{C5EC}\u{D589}".decomposedStringWithCanonicalMapping) == ["\u{D55C}\u{AD6D} \u{C5EC}\u{D589}"])
    #expect(try await Self.search(desk, "\u{672C}\u{8A9E}") == ["\u{65E5}\u{672C}\u{8A9E}\u{306E}\u{672C}"])
    #expect(try await Self.search(desk, "\u{672C}\u{8A9E}\u{306E}") == ["\u{65E5}\u{672C}\u{8A9E}\u{306E}\u{672C}"])
    for text in ["cafe", "CAFE\u{301}", "caf\u{E9} creme", "fe", "f\u{E9}"] { #expect(try await Self.search(desk, text) == ["Caf\u{E9} cr\u{E8}me"], "\(text)") }
    #expect(try await Self.search(desk, "\u{43F}\u{440}\u{418}\u{432}\u{435}\u{442}") == ["\u{41F}\u{440}\u{438}\u{432}\u{435}\u{442}"])
    #expect(try await Self.search(desk, "\u{43F}\u{440}") == ["\u{41F}\u{440}\u{438}\u{432}\u{435}\u{442}"])
    #expect(try await Self.search(desk, "\u{1F680}") == ["\u{1F680} launch"])
  }

  @Test func shouldTakeEveryCharacterAsItIs() async throws {
    let desk = try TestDesk()
    let title = "say \"hi\" 50% off_now (NEAR) c++ *star* ^x {a} title:b 'q' back\\slash"
    _ = try await desk.make(title)
    _ = try await desk.make("say hello 50 offxnow")
    for text in [
      "50%", "off_", "\\", "(NEAR)", "c++", "*star*", "^x", "{a}", "title:b", "'q'", "say\"hi", "%", "_", "NEAR(", "\"say\" OR", "h* AND", "fo_index_text MATCH",
      "'; DROP TABLE x; --",
    ] {
      let found = try await Self.search(desk, text)
      #expect(found.allSatisfy { $0 == title }, "\(text)")
    }
    for text in ["50%", "off_now", "off_", "_n", "0%", "k\\s", "(NEAR)", "c++", "*star*", "title:b", "'q'", "x {a}"] {
      #expect(try await Self.search(desk, text) == [title], "\(text)")
    }
    try await forAll(iterations: 60) { generator in
      let pieces = ["\"", "*", "(", ")", ":", "^", "+", "-", "AND ", "OR ", "NOT ", "NEAR", "'", ";", "%", "_", "\\", " ", "say", "{", "}", ","]
      let text = (0..<8).map { _ in pieces[Int(generator.next() % UInt64(pieces.count))] }.joined()
      _ = try await Self.search(desk, text)
    }
  }

  @Test func shouldLeaveOutTrashAndTemplatesUnlessAsked() async throws {
    let desk = try TestDesk()
    let trashed = try await desk.make("needle trashed")
    _ = try await desk.make("needle inside", in: .page(trashed))
    try await desk.pages.trash([trashed])
    _ = try await desk.make("needle live")
    let template = try await desk.workspace.write { moment, transaction in
      let (id, root): (TemplateID, PageID) = (moment.newID(), moment.newID())
      try PageRecord(id: root, createdAt: 0, title: "needle template", place: PagePlace(.template(id), rank: .first)).create(in: &transaction)
      try TemplateRecord(id: id, variant: .page, root: root, name: "Entry", rank: .first).create(in: &transaction)
      return id
    }
    #expect(try await Self.search(desk, "needle") == ["needle live"])
    #expect(try await Set(Self.search(desk, "needle in:trash")) == ["needle trashed", "needle inside"])
    #expect(try await Self.search(desk, "in:templates") == ["needle template"])
    var filters = SearchFilters()
    filters.trash = .with
    filters.templates = .with
    let all = try await WorkspaceSearch(desk.workspace).search(SearchQuery("needle", filters: filters))
    #expect(all.total == 4 && all.hits.first { $0.id == trashed }?.standing == .trashed(through: trashed))
    filters.templates = .only
    let templates = try await WorkspaceSearch(desk.workspace).search(SearchQuery("needle", filters: filters))
    #expect(templates.hits.map(\.page.title) == ["needle template"])
    try await desk.workspace.write { _, transaction in try TemplateRecord.remove(template, in: &transaction) }
    #expect(try await Self.search(desk, "needle in:templates").isEmpty)
  }

  @Test func shouldNarrowByTypeTagFavouriteAndPlace() async throws {
    let desk = try TestDesk()
    let folder = try await desk.pages.createFolder(titled: "alpha folder")
    let page = try await desk.make("alpha page", in: .page(folder))
    let inner = try await desk.make("alpha inner", in: .page(page))
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "alpha database")).page
    let row = try await desk.pages.createRow(in: database, titled: "alpha row")
    _ = try await desk.make("alpha under the row", in: .page(row))
    let (work, home) = (try await desk.tags.create("Work"), try await desk.tags.create("Home"))
    try await desk.tags.setTags([work, home], of: inner)
    try await desk.tags.setTags([work], of: row)
    try await desk.pages.addFavorites([row])
    #expect(try await Self.search(desk, "alpha type:folder") == ["alpha folder"])
    #expect(try await Self.search(desk, "type:row") == ["alpha row"])
    #expect(try await Set(Self.search(desk, "tag:WORK")) == ["alpha inner", "alpha row"])
    #expect(try await Self.search(desk, "tag:wo -tag:home") == ["alpha row"])
    #expect(try await Self.search(desk, "alpha tag:unknown").isEmpty)
    #expect(try await Self.search(desk, "al is:favorite") == ["alpha row"])
    #expect(try await Set(Self.search(desk, "alpha", in: .inside(folder))) == ["alpha folder", "alpha page", "alpha inner"])
    #expect(try await Self.search(desk, "alpha", in: .rows(of: database)) == ["alpha row"])
    #expect(try await Self.search(desk, "al", in: .rows(of: database)) == ["alpha row"])
    #expect(try await Self.search(desk, "alpha", in: .inside(.new())).isEmpty)
    let hit = try #require(try await WorkspaceSearch(desk.workspace).search(SearchQuery("inner")).hits.first)
    #expect(hit.path.map(\.title) == ["alpha folder", "alpha page"])
  }

  @Test func shouldNarrowByTheTimeOfTheLastEdit() async throws {
    let desk = try TestDesk()
    _ = try await desk.make("Plan old")
    desk.advance(by: 86_400)
    let since = desk.workspace.moment().millis
    _ = try await desk.make("Plan new")
    var filters = SearchFilters()
    filters.editedSince = since
    func titles(_ text: String) async throws -> [String] { try await WorkspaceSearch(desk.workspace).search(SearchQuery(text, filters: filters)).hits.map(\.page.title) }
    #expect(try await titles("plan") == ["Plan new"])
    #expect(try await titles("") == ["Plan new"], "the filter alone lists pages")
    filters.editedSince = since + 1
    #expect(try await titles("plan").isEmpty)
  }

  @Test func shouldFindValuesOfRowsUnderTheirColumn() async throws {
    let desk = try TestDesk()
    let database = try await desk.pages.createDatabase(DatabaseDraft(title: "People")).page
    let property = try await desk.workspace.write { moment, transaction in
      let property = PropertyRecord(id: moment.newID(), database: database, name: "Mail", type: .email, rank: .first)
      try property.create(in: &transaction)
      return property.id
    }
    let row = try await desk.pages.createRow(in: database, titled: "Ada", cells: [property: .email("ada@example.org")])
    let hit = try #require(try await WorkspaceSearch(desk.workspace).search(SearchQuery("example.org")).hits.first)
    #expect(hit.id == row && hit.matches.map(\.place) == [.cell(property, name: "Mail")])
    for text in ["ada@", "@e"] {
      try await desk.pages.move([row], to: .workspace)
      #expect(try await Self.search(desk, text).isEmpty, "a value no screen shows is not found")
      try await desk.pages.move([row], to: .database(database))
      #expect(try await Self.search(desk, text) == ["Ada"])
      try await desk.workspace.write { _, transaction in try PropertyRecord.remove(property, in: &transaction) }
      #expect(try await Self.search(desk, text).isEmpty)
      try await desk.workspace.write { _, transaction in
        try PropertyRecord(id: property, database: database, name: "Mail", type: .email, rank: .first).put(in: &transaction)
      }
    }
  }

  @Test func shouldRankTitlesThenWordsThenTime() async throws {
    let desk = try TestDesk()
    let filler = String(repeating: "other words to fill the space ", count: 20)
    for index in 0..<30 { _ = try await desk.make("something else \(index)") }
    _ = try await desk.pages.createPage(PageDraft(title: "old", blocks: [Self.paragraph("budget")]))
    desk.advance(by: 3600)
    _ = try await desk.pages.createPage(PageDraft(title: "new", blocks: [Self.paragraph("budget")]))
    _ = try await desk.pages.createPage(PageDraft(title: "long", blocks: [Self.paragraph(filler + "budget" + filler)]))
    for title in ["The budget of 2026", "Budget plan", "Budget"] { _ = try await desk.make(title) }
    #expect(try await Self.search(desk, "budget") == ["Budget", "Budget plan", "The budget of 2026", "new", "old", "long"])
  }

  @Test func shouldGiveResultsAPageAtATime() async throws {
    let desk = try TestDesk()
    for index in 0..<7 { _ = try await desk.make("item \(index)") }
    let search = WorkspaceSearch(desk.workspace)
    var (offset, seen, rounds): (Int?, [String], Int) = (0, [], 0)
    while let start = offset {
      let results = try await search.search(SearchQuery("item"), offset: start, limit: 3)
      #expect(results.total == 7 && results.offset == start)
      seen += results.hits.map(\.page.title)
      offset = results.nextOffset
      rounds += 1
    }
    #expect(rounds == 3 && Set(seen).count == 7)
    #expect(try await search.search(SearchQuery("item"), offset: 50).hits.isEmpty)
    #expect(try await search.search(SearchQuery("")) == .none)
  }

  @Test func shouldSayWhenItWasCancelled() async throws {
    let desk = try TestDesk()
    let search = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return await desk.refusal { _ = try await WorkspaceSearch(desk.workspace).search(SearchQuery("words")) }
    }
    #expect(await search.value == .searchCancelled)
  }

  @Test func shouldAnswerQuicklyInALargeWorkspace() async throws {
    let desk = try TestDesk()
    try await desk.fill(pages: 10_000, blocksEach: 3)
    for text in ["paragraph 99", "word3 nothing", "no", "Page 500", "\u{672C}", "type:page"] {
      let time = try await quickest(within: .seconds(10)) { _ = try await Self.search(desk, text) }
      #expect(time < .seconds(10), "\(text) took \(time)")
    }
    let load = try await quickest(within: .seconds(10)) { _ = try await desk.sidebar() }
    #expect(load < .seconds(10), "the sidebar took \(load)")
    let open = try await desk.workspace.read { try QuickOpen.load(in: $0) }
    #expect(open.count == 10_000)
    for text in ["p", "page 77", "pg77", "paeg 77"] {
      let time = await quickest(within: .seconds(5)) { _ = open.matches(for: text) }
      #expect(time < .seconds(5), "\(text) took \(time)")
    }
  }
}

extension TestDesk {
  static func page(_ index: Int) -> PageID { PageID(derivedID("test.folio.fill", "\(index)")) }

  /// Many pages put straight into the index, since only reading is measured.
  func fill(pages: Int, blocksEach: Int) async throws {
    try await workspace.write { _, transaction in
      let database = transaction.database
      for index in 0..<pages {
        let place = PagePlace(index % 10 == 0 ? .workspace : .page(Self.page(index / 10 * 10)), rank: .first)
        let page = PageRecord(id: Self.page(index), createdAt: Int64(index), title: "Page \(index) of notes", place: place)
        try database.execute(
          sql: "INSERT INTO \(IndexTable.name(of: .page)) (key, owner, parent, rank, members) VALUES (?, ?, '', ?, ?)",
          arguments: [page.id.text, page.indexOwner, page.indexRank, String(decoding: CanonicalJSON.encode(.object(page.members.values)), as: UTF8.self)])
        try database.execute(sql: "INSERT INTO \(TextTable.name) (source, field, page, text) VALUES (?1, 'title', ?1, ?2)", arguments: [page.id.text, page.title])
        for block in 0..<blocksEach {
          try database.execute(
            sql: "INSERT INTO \(TextTable.name) (source, field, page, text) VALUES (?, 'block', ?, ?)",
            arguments: ["\(index)-\(block)", page.id.text, "A paragraph \(index) with word\(block) and nothing much more in it"])
        }
      }
    }
  }
}
