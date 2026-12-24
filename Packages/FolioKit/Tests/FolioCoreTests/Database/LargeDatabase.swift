import Foundation
import GRDB
import ShadowCore
import ShadowStore

@testable import FolioCore

/// Ten thousand rows written straight into the index, since writing them as records takes longer than everything a test measures.
enum LargeDatabase {
  static let types: [PropertyType] = [.text, .number, .select, .multiSelect, .status, .date, .checkbox, .url, .email, .phone]

  static func make(rows count: Int, in desk: TestDesk) async throws -> (database: PageID, properties: [PropertyRecord], options: [PropertyID: [OptionRecord]]) {
    let database = try await desk.addPage("Large", variant: .database)
    return try await desk.workspace.write { moment, transaction in
      let ranks = Rank.between(nil, nil, count: count) ?? []
      let properties = types.enumerated().map { PropertyRecord(id: moment.newID(), database: database, name: "\($1)", type: $1, rank: ranks[$0]) }
      var options = [PropertyID: [OptionRecord]]()
      for property in properties where property.type.known?.hasOptions ?? false {
        options[property.id] = (0..<8).map { OptionRecord(id: moment.newID(), property: property.id, name: "Option \($0)", rank: ranks[$0]) }
      }
      for property in properties { try property.create(in: &transaction) }
      for option in options.values.joined() { try option.create(in: &transaction) }
      let pages = try transaction.database.makeStatement(sql: "INSERT INTO fo_index_page (key, owner, parent, rank, members) VALUES (?, ?, '', ?, ?)")
      let cells = try transaction.database.makeStatement(sql: "INSERT INTO fo_index_cell (key, owner, parent, rank, members) VALUES (?, ?, ?, '', ?)")
      for index in 0..<count {
        let id: PageID = moment.newID()
        let page = PageRecord(id: id, createdAt: moment.millis + Int64(index), title: "Row \(index * 7919 % count)", place: PagePlace(.database(database), rank: ranks[index]))
        try pages.execute(arguments: [id.text, page.indexOwner, page.indexRank, text(page)])
        for property in properties {
          let cell = CellRecord(row: id, property: property.id, value: value(property.type.known ?? .text, index, options[property.id] ?? []))
          try cells.execute(arguments: [UUID.v7().uuidString, id.text, property.id.text, text(cell)])
        }
      }
      return (database, properties, options)
    }
  }

  private static func text(_ record: some FolioRecord) -> String {
    String(decoding: CanonicalJSON.encode(.object(record.members.values.merging(record.identityMembers) { $1 })), as: UTF8.self)
  }

  private static func value(_ type: PropertyType, _ index: Int, _ options: [OptionRecord]) -> CellValue {
    switch type {
    case .number: .number(Decimal(index * 37 % 1000))
    case .select, .status: .option(options[index % options.count].id)
    case .multiSelect: .options([options[index % options.count].id, options[(index + 3) % options.count].id])
    case .date: .date(DateValue(CivilDate(dayNumber: 20_000 + index % 400)))
    case .checkbox: .checkbox(index.isMultiple(of: 2))
    case .url: .url("https://example.com/\(index)")
    case .email: .email("row\(index)@example.com")
    case .phone: .phone("+1 555 \(index)")
    default: .text(RichText("Note number \(index)"))
    }
  }
}
