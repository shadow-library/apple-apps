import Foundation
import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("CellChangeText", TestTimeLimit.standard)
struct CellChangeTextTests {
  @Test func shouldSayWhatBecameOfARowsValues() async throws {
    let desk = try TestDesk()
    let friend = try await desk.addPage("", [])
    let ranks = try #require(Rank.between(nil, nil, count: 3))
    let database = PageID.new()
    let (status, due, people, gone) = (PropertyID.new(), PropertyID.new(), PropertyID.new(), PropertyID.new())
    let open = OptionID.new()
    try await desk.workspace.write { _, transaction in
      try PropertyRecord(id: status, database: database, name: "Status", type: .select, rank: ranks[2]).create(in: &transaction)
      try PropertyRecord(id: due, database: database, name: "Due", type: .date, rank: ranks[0]).create(in: &transaction)
      try PropertyRecord(id: people, database: database, name: "People", type: .relation, rank: ranks[1]).create(in: &transaction)
      try OptionRecord(id: open, property: status, name: "Open", rank: ranks[0]).create(in: &transaction)
    }
    let changes = [
      CellChange(property: gone, before: .checkbox(true), after: .text("words")),
      CellChange(property: status, before: nil, after: .option(open)),
      CellChange(property: due, before: .date(DateValue(try #require(CivilDate("2026-03-09")))), after: nil),
      CellChange(property: people, before: .relation([friend]), after: .relation([])),
    ]
    let texts = try await desk.workspace.read { reads in
      try CellChangeText.load(changes, locale: Locale(identifier: "en_US"), yes: "Yes", no: "No", untitled: "Untitled", in: reads)
    }
    #expect(texts.map(\.name) == ["Due", "People", "Status", nil])
    #expect(texts.map(\.before) == ["Mar 9, 2026", "Untitled", "", "true"])
    #expect(texts.map(\.after) == ["", "", "Open", "words"])
  }
}
