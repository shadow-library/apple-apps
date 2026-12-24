import Foundation
import ShadowCore

/// Ten folders of nine pages with ten subpages each, a page of five hundred blocks and two thousand rows. The words repeat on purpose, so that a search finds many
/// pages; `needle` is on one page alone. A short page holds one block and a row two values, since a debug build spends more than a millisecond on every record.
enum UITestLargeWorkspace {
  static let needle = "saffron lantern"

  private static let topics = ["Orchard", "Harbor", "Workshop", "Library", "Meadow", "Kitchen", "Station", "Gallery", "Observatory", "Greenhouse"]
  private static let things = ["Inventory", "Schedule", "Repairs", "Visitors", "Suppliers", "Minutes", "Sketches", "Budget", "Checklist"]
  private static let details = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October"]
  private static let sentences = [
    "The delivery came early and everything was unpacked before noon.", "Nobody could find the second key, so the side door stays closed for now.",
    "Two of the lamps need new bulbs, and the third one needs a new cable.", "The numbers from last month are close to what was planned.",
    "Ask again next week, when the new timetable is out.", "It rained all afternoon, which gave us time to sort the shelves.",
    "The old list was missing four entries, which are added below.",
  ]
  private static let verbs = ["Check", "Order", "Repair", "Measure", "Paint", "Move", "Count", "Label"]
  private static let objects = ["the shelves", "the north window", "the spare parts", "the benches", "the water tank", "the signs", "the tool chest"]

  static func content() -> UITestContent {
    var builder = UITestBuilder(.large)
    for (folder, topic) in topics.enumerated() { addFolder(folder + 1, topic, to: &builder) }
    addLongPage(to: &builder)
    addRecords(to: &builder)
    return UITestContent(bundle: builder.bundle, settings: SettingsRecord(name: "Large Workspace", weekStart: 1, starterAdded: true))
  }

  /// `folder-01`, `page-01-1` and `page-01-1-01`.
  private static func addFolder(_ folder: Int, _ topic: String, to builder: inout UITestBuilder) {
    let key = padded(folder, 2)
    builder.add("folder-\(key)", topic, .symbol("folder", .teal), variant: .folder, madeAt: 400 - folder, editedAt: 9000 + folder)
    for (index, thing) in things.enumerated() {
      let page = "page-\(key)-\(index + 1)"
      add(page, "\(topic) \(thing)", in: builder.inside("folder-\(key)"), number: folder * 100 + index, to: &builder)
      for (inner, detail) in details.enumerated() {
        let number = folder * 1000 + index * 10 + inner
        add("\(page)-\(padded(inner + 1, 2))", "\(topic) \(thing), \(detail)", in: builder.inside(page), number: number, to: &builder)
      }
    }
  }

  private static func add(_ key: String, _ title: String, in container: PageContainer, number: Int, to builder: inout UITestBuilder) {
    let body = builder.body(key)
    let hidden = key == "page-07-4-08" ? " Behind it stood a \(needle)." : ""
    builder.add(
      key, title, in: container, madeAt: 30 + number % 300, editedAt: 24 + number * 7 % 700,
      [body.block("text", .paragraph, RichText(sentence(number) + " " + sentence(number / 7 + 3) + hidden))])
  }

  /// A heading, then nine lines, fifty times: `long-page.section-01`, `long-page.section-01.1` and so on.
  private static func addLongPage(to builder: inout UITestBuilder) {
    let body = builder.body("long-page")
    let blocks = (1...50).flatMap { section in
      [body.block("section-\(padded(section, 2))", .heading2, RichText("Section \(section)"))]
        + (1...9).map { line in
          let type: BlockType = line % 9 == 0 ? .todo : line % 4 == 0 ? .bulleted : .paragraph
          return body.block("section-\(padded(section, 2)).\(line)", type, RichText(sentence(section * 5 + line)))
        }
    }
    builder.add("long-page", "Long Page", .symbol("text.page", .purple), madeAt: 100, editedAt: 3, blocks)
  }

  /// `record-0001` to `record-2000` in the database `records`.
  private static func addRecords(to builder: inout UITestBuilder) {
    var records = UITestDatabase("records", in: builder)
    let states = ["to-do", "in-progress", "done"]
    records.property(
      "status", "Status", .status, choices: [("to-do", "To do", .gray, .todo), ("in-progress", "In progress", .blue, .active), ("done", "Done", .green, .done)])
    records.property("due", "Due", .date)
    let (status, due) = (records.field("status"), records.field("due"))
    records.view("table", "All Records", .table)
    records.view("board", "Board", .board, showing: ["due"]) { $0.grouping = GroupingRule(status) }
    records.view("calendar", "Calendar", .calendar) { $0.options.dateField = due }
    builder.add(records, "Records", .symbol("tablecells", .green), editedAt: 1)
    let today = FolioUITestScenario.today
    let properties: [PropertyID] = ["status", "due"].map { builder.scenario.id("records.\($0)") }
    let options = states.map { records.option($0, of: "status") }
    for number in 1...2000 {
      let title = "\(verbs[number % verbs.count]) \(objects[number % objects.count]) \(padded(number, 4))"
      let values: [CellValue] = [.option(options[number % 3]), .date(DateValue(today.adding(days: number * 13 % 730 - 365)))]
      builder.add(
        "record-\(padded(number, 4))", title, in: .database(records.id), madeAt: 40 + number % 200, editedAt: 48 + number % 900,
        cells: Dictionary(uniqueKeysWithValues: zip(properties, values)))
    }
  }

  private static func sentence(_ number: Int) -> String { sentences[number % sentences.count] }

  private static func padded(_ number: Int, _ width: Int) -> String {
    let text = String(number)
    return String(repeating: "0", count: max(width - text.count, 0)) + text
  }
}
