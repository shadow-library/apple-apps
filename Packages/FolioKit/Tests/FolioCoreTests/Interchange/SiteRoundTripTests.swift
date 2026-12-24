import Foundation
import ShadowCore
import Testing

@testable import FolioCore

/// Web pages and tables are for reading elsewhere. What they show still comes back.
@Suite("Round trip of pages and tables", TestTimeLimit.standard)
struct SiteRoundTripTests {
  @Test(arguments: Trip.Way.allCases) func shouldBringAWebsiteBack(_ way: Trip.Way) async throws {
    let whole = try await WholeWorkspace.make()
    let trip = try await Trip(whole.desk, as: .html)
    let (content, text) = try await trip.bring(way)
    // The list of contents and the styles are no pages.
    #expect(content.warnings == ["skipped_file index.html", "skipped_file style.css"])
    // Every page is where it was, in the same order; rows with texts of their own are pages in the database's.
    #expect(
      content.outline == [
        "Home", "  Guide: Start / Here", "  Tasks", "    Write, \"quoted\"", "      Under a row", "Archive", "  Old Notes", "  Inner folder", "    Empty folder", "    Target",
        "People", "Untitled", "Every block",
      ])
    #expect(text["/Home"][1] == "tags tag work, tag two words")

    let wanted = try await WorkspaceText(trip.source)
    // Attachments come without their sizes, a view as a link to its database with a table, and what is in a conditional block without it.
    func plain(_ line: String) -> String {
      var line = line.replacing("\"height\":3,", with: "").replacing(",\"width\":4}", with: "}")
      for part in [",\"wrap\":true", ",\"width\":120"] { line = line.replacing(part, with: "") }
      return line
    }
    let page = "/Every block"
    let views = wanted[page].enumerated().filter { $0.element.hasPrefix("database_view") }.map(\.offset)
    #expect(views.count == 2)
    let left = wanted[page].dropFirst(2).filter { !$0.hasPrefix("database_view") && !$0.hasPrefix("conditional") }
    let own: [String] = left.map { $0 == "  paragraph \"Only for clients\"" ? "paragraph \"Only for clients\"" : plain($0) }
    let found: [String] = Array(text[page].dropFirst(2))
    #expect(found.contains("page_link {\"page\":\"/Home/Tasks\"} "))
    // Nothing is missing, and what is more are the tables of the views.
    let change = found.difference(from: own)
    #expect(change.removals.isEmpty, "\(change.removals)")
    #expect(change.insertions.count == 11)

    for name in ["/Home/Guide: Start / Here", "/Archive/Old Notes", "/Archive/Inner folder/Target", "/Home/Tasks/Write, \"quoted\"/Under a row"] {
      #expect(wanted[name].dropFirst() == text[name].dropFirst(), "\(name)")
    }
    #expect(wanted["/Home/Guide: Start / Here"][0] == text["/Home/Guide: Start / Here"][0])
    // A row's values stand above its text.
    let row = content.lines(try content.page("Write, \"quoted\""))
    for line in ["  table_row Labels Work, Home", "  table_row Files Report.pdf", "  table_row Points 2.5"] { #expect(row.contains(line), "\(line)") }
    #expect(row.suffix(2) == ["file <Report.pdf>", "paragraph The row's text."])
    let table = content.lines(try content.page("Tasks"))
    #expect(table.count == 6)
    #expect(table[2].hasPrefix("  table_row [Write, \"quoted\"|Write, \"quoted\"] "))
  }

  /// Written for a program, a table has every value whole; for a person, as it looks.
  @Test(arguments: [ValueText.Form.data, .display]) func shouldBringTablesBack(_ form: ValueText.Form) async throws {
    let whole = try await WholeWorkspace.make()
    let trip = try await Trip(whole.desk, as: .csv) { $0.values = form }
    let (content, _) = try await trip.bring()
    #expect(content.warnings == [])
    #expect(content.outline == ["#People", "  -Ada", "  -Grace, \"Amazing\" Hopper", "#Tasks", "  -Write, \"quoted\"", "  -Read", "  -Plan"])
    let tasks = try content.page("Tasks")
    #expect(
      content.columns(tasks) == [
        "Notes: text", "Points: number", "Priority: text", "Labels: text", "Status: text", "Due: date", "Urgent: checkbox", "People: text", "Files: text", "Blocks: text",
        "Blocked By: text", "Owners: text", "Double: text", "Budget: number", "Site: url", "Mail: email", "Phone: phone", "Made: date", "Changed: date", "Span: date",
        "Tags: text", "Created: created_time", "Edited: edited_time",
      ])
    let write: [String: String] = [
      "Notes": "Two bold\nlines", "Points": "2.5", "Priority": "High", "Labels": "Work, Home", "Status": "Doing", "Due": "2026-03-09", "Urgent": "yes", "People": "Ada",
      "Files": "Report.pdf", "Blocks": "Plan", "Tags": "work", "Made": "2026-03-09T09:00", "Changed": "2026-03-09T09:00",
    ]
    #expect(try content.cells(try content.page("Write, \"quoted\"")) == write)
    let plan = try content.page("Plan")
    let planned: [String: String] = [
      "Notes": "Ask Ada by then; see this", "Points": "-3", "Status": "To Do", "Urgent": "no", "Blocked By": "Write, \"quoted\", Read",
      "Owners": "Grace, \"Amazing\" Hopper, Ada", "Budget": "1234.5", "Site": "url(\"https://example.com/a?b=c,d\")", "Mail": "email(\"ada@example.com\")",
      "Phone": "phone(\"+49 30 1234\")", "Span": "2026-03-09T09:00/2026-03-11T17:30", "Made": "2026-03-09T09:00", "Changed": "2026-03-09T09:00",
    ]
    #expect(try content.cells(plan) == planned)
    #expect(plan.page.createdAt == 1_773_046_800_000)
    #expect(tasks.database?.properties.first { $0.name == "Budget" }?.config.currency == (form == .display ? "EUR" : nil))
  }

  /// Values that are the same again and again are choices, as they were.
  @Test func shouldFindTheChoicesOfATable() async throws {
    let tasks = try await TaskDatabase.make()
    for number in 0..<12 {
      _ = try await tasks.add(
        "Nr. \(number)",
        [
          tasks.priority: .option(tasks.priorities[number % 3]), tasks.labels: .options(number % 2 == 0 ? tasks.labelOptions : [tasks.labelOptions[0]]),
          tasks.points: .number(Decimal(number) / 4),
        ])
    }
    for format in [ExportFormat.markdown, .csv] {
      var trip = try await Trip(tasks.desk, as: format)
      trip.files["folio.json"] = nil
      let (content, _) = try await trip.bring()
      let database = try #require(content.bundle.pages.values.first { $0.database != nil })
      let types = Dictionary(uniqueKeysWithValues: (database.database?.properties ?? []).map { ($0.name, $0.type) })
      let kinds: [StoredChoice<PropertyType>?] = [types["Priority"], types["Labels"], types["Points"]]
      #expect(kinds == [.known(.select), .known(.multiSelect), .known(.number)])
      let cells = try content.cells(try content.page("Nr. 4"))
      #expect([cells["Priority"], cells["Labels"], cells["Points"]] == ["Medium", "Home|Work", "1"])
    }
  }
}
