import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("Export of large workspaces", .serialized, TestTimeLimit.property)
struct ExportSpeedTests {
  /// Far more than each takes, so that only work that grows out of proportion fails.
  private static let limit = Duration.seconds(60)

  private static func measure(_ desk: TestDesk, _ name: String, _ check: (ExportResult) -> Bool) async throws {
    let clock = ContinuousClock()
    for format in ExportFormat.allCases where format != .csv || name.contains("rows") {
      let folder = try ArchiveFolder()
      let start = clock.now
      let result = try await desk.exporter().export(.workspace, as: format, to: folder.url, fetching: nil)
      let time = start.duration(to: clock.now)
      print("Exporting \(name) as \(format.rawValue): \(time), \(result.bytes) bytes")
      #expect(check(result) && time < limit)
    }
    let start = clock.now
    let document = try await desk.exporter().printDocument(.workspace)
    let time = start.duration(to: clock.now)
    print("Preparing \(name) for print: \(time)")
    #expect(!document.pages.isEmpty && time < limit)
  }

  @Test func shouldExportManyRows() async throws {
    let desk = try TestDesk()
    _ = try await LargeDatabase.make(rows: 2_000, in: desk)
    try await Self.measure(desk, "2,000 rows") { $0.counts.rows == 2_000 }
  }

  @Test func shouldExportManyPages() async throws {
    let desk = try TestDesk()
    try await desk.fill(pages: 2_000, blocksEach: 0)
    try await desk.fill(blocks: 3, on: (0..<2_000).map(TestDesk.page))
    try await Self.measure(desk, "2,000 pages") { $0.counts.pages == 2_000 }
  }

  @Test func shouldExportALongPage() async throws {
    let desk = try TestDesk()
    let page = try await desk.addPage("Long")
    try await desk.fill(blocks: 5_000, on: [page])
    try await Self.measure(desk, "a page of 5,000 blocks") { $0.counts.pages == 1 && $0.bytes > 100_000 }
  }
}

extension TestDesk {
  /// Many blocks put straight into the index, since only reading is measured.
  fileprivate func fill(blocks count: Int, on pages: [PageID]) async throws {
    try await workspace.write { moment, transaction in
      let ranks = Rank.between(nil, nil, count: count) ?? []
      let statement = try transaction.database.makeStatement(sql: "INSERT INTO \(IndexTable.name(of: .block)) (key, owner, parent, rank, members) VALUES (?, ?, ?, ?, ?)")
      let types: [BlockType] = [.paragraph, .bulleted, .numbered, .todo, .heading2]
      for (number, page) in pages.enumerated() {
        for index in 0..<count {
          let link = InlineSpan("another", InlineStyle(target: .page(pages[(number + index) % pages.count])))
          let text = RichText("Line \(index) of a page with enough words to look like one that somebody wrote, and a link to ") + RichText([link])
          let record = BlockRecord(id: moment.newID(), place: BlockPlace(page: page, rank: ranks[index]), type: .known(types[index % types.count]), text: BlockText(text))
          let members = String(decoding: CanonicalJSON.encode(.object(record.members.values)), as: UTF8.self)
          try statement.execute(arguments: [record.id.text, record.indexOwner, record.indexParent, record.indexRank, members])
        }
      }
    }
  }
}
