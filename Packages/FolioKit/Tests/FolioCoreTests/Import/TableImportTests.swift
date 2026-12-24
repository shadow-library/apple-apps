import Foundation
import Testing

@testable import FolioCore

@Suite("Import tables", TestTimeLimit.standard)
struct TableImportTests {
  @Test func shouldMakeADatabaseOfATable() async throws {
    let desk = try ImportDesk()
    let table = "Code,Name,Price,Bought,Shop\n7,Rope,\"1,200.50\",2026-02-03,https://ropes.example\n8,\"Cleat, brass\",14,2026-02-04,\n,,,,\n9,,3,,\n"
    let found = try await desk.bring(try desk.place(["Stores.csv": table], in: "T").appending(path: "Stores.csv"))
    #expect(found.outline == ["#Stores", "  -Rope", "  -Cleat, brass", "  -"])
    #expect(found.columns(try found.page("Stores")) == ["Code: number", "Price: number", "Bought: date", "Shop: url"])
    #expect(try found.cells(try found.page("Rope"))["Price"] == "1200.5")
    #expect(try found.cells(try found.page("")) == ["Code": "9", "Price": "3"])
    #expect(found.plan.counts == ImportPlan.Counts(pages: 0, folders: 0, databases: 1, rows: 3))
    #expect(found.warnings.isEmpty)
  }

  @Test func shouldReadASpreadsheetFromAnotherCountry() async throws {
    let desk = try ImportDesk()
    let table = "Name;Größe;Datum\nTau;1.200,5;03.02.2026\nKlampe;3,25;14.02.2026\n"
    let data = try #require(table.data(using: .isoLatin1))
    let found = try await desk.bring(try desk.place(["Lager.csv": data], in: "T").appending(path: "Lager.csv"))
    #expect(found.columns(try found.page("Lager")) == ["Größe: number", "Datum: date"])
    #expect(try found.cells(try found.page("Tau")) == ["Größe": "1200.5", "Datum": "2026-02-03"])
  }

  @Test func shouldAskHowUnclearDatesAreRead() async throws {
    let desk = try ImportDesk()
    let url = try desk.place(["Days.csv": "Name,Day\na,3/9/2026\nb,4/5/2026\n"], in: "T").appending(path: "Days.csv")
    let unclear = try await desk.bring(url)
    #expect(unclear.columns(try unclear.page("Days")) == ["Day: text"])
    #expect(unclear.warnings == ["unclear_dates Days.csv | Day"])
    let read = try await desk.bring(url, options: ImportOptions(dayOrder: .dayFirst))
    #expect(try read.cells(try read.page("a")) == ["Day": "2026-09-03"])
    #expect(read.warnings.isEmpty)
  }

  @Test func shouldTakeTheHeaderRowAsTold() async throws {
    let desk = try ImportDesk()
    let url = try desk.place(["Plain.csv": "Rope,12\nCleat,14\n"], in: "T").appending(path: "Plain.csv")
    let found = try await desk.bring(url, options: ImportOptions(hasHeaderRow: false))
    #expect(found.outline == ["#Plain", "  -Rope", "  -Cleat"])
    #expect(found.columns(try found.page("Plain")) == ["Column 2: number"])
    let named = try await desk.bring(url, options: ImportOptions(hasHeaderRow: true))
    #expect(named.columns(try named.page("Plain")) == ["12: number"])
  }

  @Test func shouldKeepColumnsOfOneNameApart() async throws {
    let desk = try ImportDesk()
    let found = try await desk.bring(try desk.place(["Two.csv": "Name,Note,note,,Note 2\na,1st,2nd,3rd,4th\n"], in: "T").appending(path: "Two.csv"))
    let cells = try found.cells(try found.page("a"))
    #expect(Set(cells.values) == ["1st", "2nd", "3rd", "4th"])
    #expect(Set(cells.keys.map { $0.lowercased() }).count == 4)
  }

  @Test func shouldBringInALargeTable() async throws {
    func table(_ rows: Int) -> String {
      let lines = (0..<rows).map { "Row \($0),\($0),\(["red", "green", "blue"][$0 % 3]),2026-01-\(String(format: "%02d", $0 % 28 + 1)),some words about \($0)" }
      return (["Name,Number,Kind,Day,Note"] + lines).joined(separator: "\n")
    }
    let desk = try ImportDesk()
    for count in [2_500, 10_000] { _ = try desk.place(["\(count).csv": table(count)], in: "Large") }
    let grown = try await growth(from: 2_500) { count in
      let plan = try await desk.importer.plan([desk.folder.url.appending(path: "Large/\(count).csv")])
      #expect(plan.outline.map(\.rows) == [count])
    }
    #expect(grown < 8)
    let rows = 1_500
    let found = try await desk.bring(try desk.place(["Some.csv": table(rows)], in: "T").appending(path: "Some.csv"))
    #expect(found.outline == ["#Some"] + (0..<rows).map { "  -Row \($0)" })
    #expect(found.columns(try found.page("Some")) == ["Number: number", "Kind: select", "Day: date", "Note: text"])
  }

  @Test func shouldRefuseMorePagesThanAllowed() async throws {
    let desk = try ImportDesk()
    let url = try desk.place(["Many.csv": "Name\n" + (0..<50).map { "r\($0)\n" }.joined()], in: "T").appending(path: "Many.csv")
    var options = ImportOptions()
    options.limits.pages = 20
    #expect(await desk.desk.refusal { _ = try await desk.importer.plan([url], options: options) } == .importTooLarge)
  }

  /// Every file about a database can bring columns the others lack, and each row has a place for all of them.
  @Test func shouldRefuseATableWithoutEnd() throws {
    func table(_ columns: Int, rows: Int, _ names: String) -> ImportedTable {
      let line = Array(repeating: "", count: columns)
      let text = CSVTable(rows: [["Name"] + (0..<columns).map { "\(names)\($0)" }] + Array(repeating: ["row"] + line, count: rows), separator: .comma)
      return ImportedTable(text, isExport: true, hasHeaderRow: nil, columnName: "Column")
    }
    var known = table(1, rows: 100_000, "a")
    try known.merge([table(20, rows: 1, "b")])
    #expect(known.columns.count == 21)
    let error = #expect(throws: FolioError.self) { try known.merge([table(40, rows: 1, "c")]) }
    #expect(error?.reason == .importTooLarge)
  }
}
