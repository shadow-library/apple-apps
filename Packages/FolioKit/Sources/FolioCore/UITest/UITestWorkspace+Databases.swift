import Foundation
import ShadowCore

/// `tasks` has a property of every type and a view of every layout; `people` is what its relation leads to.
extension UITestBuilder {
  mutating func addDatabases(_ files: UITestFiles, on today: CivilDate) {
    let people = people()
    let tasks = tasks(people)
    add(tasks, "Tasks", .symbol("checklist", .green), editedAt: 6)
    addTasks(to: tasks, files, on: today)
    add(people, "People", .symbol("person.2", .blue), editedAt: 90)
    addPeople(to: people)
  }

  private func people() -> UITestDatabase {
    var people = UITestDatabase("people", in: self)
    people.property("role", "Role", .select, choices: [("family", "Family", .pink, nil), ("trade", "Trade", .brown, nil)])
    people.property("rate", "Day Rate", .number) { config in
      config.numberStyle = .currency
      config.currency = "USD"
    }
    people.property("tasks", "Tasks", .relation) { config in
      config.relatedDatabase = scenario.id("tasks")
      config.mirrors = scenario.id("tasks.people")
    }
    people.view("table", "Everyone", .table)
    return people
  }

  private func tasks(_ people: UITestDatabase) -> UITestDatabase {
    var tasks = UITestDatabase("tasks", in: self)
    tasks.property(
      "status", "Status", .status, choices: [("to-do", "To do", .gray, .todo), ("in-progress", "In progress", .blue, .active), ("done", "Done", .green, .done)])
    tasks.property("due", "Due", .date)
    tasks.property("area", "Area", .select, choices: [("garden", "Garden", .green, nil), ("house", "House", .orange, nil), ("travel", "Travel", .purple, nil)])
    tasks.property("labels", "Labels", .multiSelect, choices: [("urgent", "Urgent", .red, nil), ("outside", "Outside", .teal, nil), ("heavy", "Heavy", .brown, nil)])
    tasks.property("people", "People", .relation) { $0.relatedDatabase = people.id }
    tasks.property("cost", "Cost", .number) { config in
      config.numberStyle = .currency
      config.currency = "USD"
      config.decimals = 2
    }
    tasks.property("help", "Help", .rollup) { config in
      config.rollupRelation = scenario.id("tasks.people")
      config.rollupField = people.field("rate")
      config.rollupFunction = .sum
    }
    let (cost, help) = (tasks.field("cost").text, tasks.field("help").text)
    tasks.property("total", "Total", .formula) { $0.formula = "sum(prop(\"\(cost)\"), prop(\"\(help)\"))" }
    tasks.property("approved", "Approved", .checkbox)
    tasks.property("notes", "Notes", .text)
    tasks.property("link", "Link", .url)
    tasks.property("email", "Email", .email)
    tasks.property("phone", "Phone", .phone)
    tasks.property("files", "Files", .files)
    tasks.property("made", "Made", .createdTime)
    tasks.property("changed", "Changed", .editedTime)
    addViews(to: &tasks)
    return tasks
  }

  private func addViews(to tasks: inout UITestDatabase) {
    let (status, due) = (tasks.field("status"), tasks.field("due"))
    let done = tasks.option("done", of: "status")
    let cost = tasks.field("cost")
    tasks.view("table", "All Tasks", .table) { $0.options.calculations = [cost: .sum] }
    tasks.view("board", "Board", .board, showing: ["area", "due", "people"]) { $0.grouping = GroupingRule(status) }
    tasks.view("list", "Still Open", .list, showing: ["status", "due"]) { view in
      view.filter = .all([.condition(FilterCondition(status, .notEquals, .options([done])))])
      view.sorts = [SortRule(due)]
    }
    tasks.view("gallery", "Gallery", .gallery, showing: ["area", "labels"])
    tasks.view("calendar", "Calendar", .calendar) { $0.options.dateField = due }
    tasks.view("timeline", "Timeline", .timeline) { $0.options.dateField = due }
  }

  /// Twelve rows around `today`: one overdue, one due today with a time, some that take days, one without a date and one with nothing but its title.
  private mutating func addTasks(to tasks: UITestDatabase, _ files: UITestFiles, on today: CivilDate) {
    let orders = body("order-plants")
    let row = UITestTasks(tasks: tasks, today: today)
    add(
      "order-plants", "Order the Plants", .emoji("🪴"), in: .database(tasks.id), madeAt: 14, editedAt: 4,
      [
        orders.block("intro", .paragraph, "Everything on " + orders.mention("plant-list", "Plant List") + ", delivered in one go."),
        orders.block("call", .todo, "Call the nursery"),
      ],
      cells: row.cells(
        status: "in-progress", due: 1, area: "garden", labels: ["urgent"], people: ["ana"], cost: 240,
        besides: [
          "approved": .checkbox(true), "notes": .text("Ask for delivery on Friday"), "link": .url("https://example.com/nursery"), "email": .email("orders@example.com"),
          "phone": .phone("+1 555 0123"), "files": .files([files.list, files.picture]),
        ])
    ) { $0.cover = .image(files.picture, offset: 500) }
    let rows: [(key: String, title: String, tags: [String], cells: [PropertyID: CellValue])] = [
      ("dig-beds", "Dig the New Beds", [], row.cells(status: "to-do", due: 2, days: 3, area: "garden", labels: ["outside", "heavy"], people: ["ana", "ben"])),
      ("book-train", "Book the Train", ["planning"], row.cells(status: "done", due: -7, area: "travel", cost: Decimal(string: "118.5"), besides: ["approved": .checkbox(true)])),
      ("call-plumber", "Call the Plumber", [], row.cells(status: "to-do", due: 0, minute: 14 * 60 + 30, area: "house", labels: ["urgent"], people: ["clara"])),
      ("paint-shelf", "Paint the Kitchen Shelf", [], row.cells(status: "to-do", due: 5, days: 2, area: "house", cost: 35)),
      ("renew-passport", "Renew the Passport", ["planning"], row.cells(status: "in-progress", due: 18, area: "travel", cost: 130)),
      ("clean-gutters", "Clean the Gutters", [], row.cells(status: "to-do", area: "house", labels: ["outside"], people: ["ben"])),
      ("pick-hotel", "Pick a Hotel", [], row.cells(status: "done", due: -10, area: "travel", cost: 480, besides: ["approved": .checkbox(true)])),
      ("build-compost", "Build a Compost Bin", ["outdoors"], row.cells(status: "to-do", due: 9, days: 3, area: "garden", labels: ["heavy"], cost: 60)),
      ("fix-gate", "Fix the Gate", [], row.cells(status: "to-do", due: -5, area: "garden", labels: ["urgent", "outside"], people: ["clara"], cost: 45)),
      ("plan-menu", "Plan the Menu", [], [:]),
      ("sort-photos", "Sort the Photos", [], row.cells(status: "done", due: -18, area: "house")),
    ]
    for (index, entry) in rows.enumerated() {
      add(entry.key, entry.title, in: .database(tasks.id), madeAt: 24 - index, editedAt: 100 + index * 7, tags: entry.tags, cells: entry.cells)
    }
  }

  private mutating func addPeople(to people: UITestDatabase) {
    let rows: [(key: String, name: String, role: String, rate: Decimal?)] = [
      ("ana", "Ana Lindqvist", "family", nil), ("ben", "Ben Okafor", "trade", 150), ("clara", "Clara Moreau", "trade", 220), ("dev", "Dev Patel", "family", nil),
    ]
    for (index, person) in rows.enumerated() {
      var cells: [PropertyID: CellValue] = [scenario.id("people.role"): .option(people.option(person.role, of: "role"))]
      cells[scenario.id("people.rate")] = person.rate.map { .number($0) }
      add(person.key, person.name, in: .database(people.id), madeAt: 55, editedAt: 400 + index, cells: cells)
    }
  }
}

/// Writes a task's values by the keys of its choices.
private struct UITestTasks {
  let tasks: UITestDatabase
  let today: CivilDate

  /// `due` counts days from `today`, and `days` is how many the task takes.
  func cells(
    status: String, due: Int? = nil, minute: Int? = nil, days: Int = 1, area: String, labels: [String] = [], people: [String] = [], cost: Decimal? = nil,
    besides: [String: CellValue] = [:]
  ) -> [PropertyID: CellValue] {
    var values = besides
    values["status"] = .option(tasks.option(status, of: "status"))
    values["area"] = .option(tasks.option(area, of: "area"))
    values["due"] = due.map { offset in
      let first = today.adding(days: offset)
      return .date(DateValue(first, minute: minute, end: days > 1 ? first.adding(days: days - 1) : nil))
    }
    values["labels"] = labels.isEmpty ? nil : .options(labels.map { tasks.option($0, of: "labels") })
    values["people"] = people.isEmpty ? nil : .relation(people.map { tasks.scenario.id($0) })
    values["cost"] = cost.map { .number($0) }
    return Dictionary(uniqueKeysWithValues: values.map { (tasks.scenario.id("\(tasks.key).\($0.key)"), $0.value) })
  }
}
