import Foundation

public enum GalleryGroup: String, CaseIterable, Hashable, Sendable {
  case work
  case planning
  case personal
}

/// A built-in template. The names of the cases are stable; every text of the built-in templates is in this file.
public enum GalleryTemplate: String, CaseIterable, Hashable, Sendable, Identifiable {
  case meetingNotes = "meeting_notes"
  case dailyJournal = "daily_journal"
  case weeklyReview = "weekly_review"
  case projectPlan = "project_plan"
  case taskTracker = "task_tracker"
  case readingList = "reading_list"
  case habitTracker = "habit_tracker"
  case decisionRecord = "decision_record"
  case tripPlan = "trip_plan"
  case recipe

  public var id: String { rawValue }

  public var name: String {
    switch self {
    case .meetingNotes: "Meeting Notes"
    case .dailyJournal: "Daily Journal"
    case .weeklyReview: "Weekly Review"
    case .projectPlan: "Project Plan"
    case .taskTracker: "Task Tracker"
    case .readingList: "Reading List"
    case .habitTracker: "Habit Tracker"
    case .decisionRecord: "Decision Record"
    case .tripPlan: "Trip Plan"
    case .recipe: "Recipe"
    }
  }

  public var summary: String {
    switch self {
    case .meetingNotes: "Agenda, notes and action items. Asks who the meeting is with and adds the sections that fit."
    case .dailyJournal: "A new page every day, kept in a Journal folder."
    case .weeklyReview: "Look back on the week and choose what matters in the next one."
    case .projectPlan: "Goal, scope and risks, with a task board of its own."
    case .taskTracker: "Tasks with a status, a priority and a due date, as a table, a board and a calendar."
    case .readingList: "Books you want to read, are reading and have finished, with your rating."
    case .habitTracker: "One row a day and a box for each habit."
    case .decisionRecord: "What was decided, why, and what else was considered."
    case .tripPlan: "Bookings, days and a packing list for one trip."
    case .recipe: "Ingredients beside the steps, with room for your own notes."
    }
  }

  public var icon: PageIcon {
    switch self {
    case .meetingNotes: .symbol("person.2", .blue)
    case .dailyJournal: .symbol("book.closed", .orange)
    case .weeklyReview: .symbol("arrow.triangle.2.circlepath", .teal)
    case .projectPlan: .symbol("flag", .purple)
    case .taskTracker: .symbol("checklist", .green)
    case .readingList: .symbol("books.vertical", .brown)
    case .habitTracker: .symbol("repeat", .pink)
    case .decisionRecord: .symbol("signpost.right", .yellow)
    case .tripPlan: .symbol("airplane", .blue)
    case .recipe: .symbol("fork.knife", .red)
    }
  }

  public var group: GalleryGroup {
    switch self {
    case .meetingNotes, .projectPlan, .decisionRecord: .work
    case .taskTracker, .weeklyReview, .tripPlan: .planning
    case .dailyJournal, .readingList, .habitTracker, .recipe: .personal
    }
  }

  public var variant: TemplateVariant {
    switch self {
    case .taskTracker, .readingList, .habitTracker: .database
    case .meetingNotes, .dailyJournal, .weeklyReview, .projectPlan, .decisionRecord, .tripPlan, .recipe: .page
    }
  }

  /// Puts the content into the builder and returns the template's record.
  func build(with builder: inout TemplateBuilder, on today: CivilDate) -> TemplateRecord {
    var template = TemplateRecord(id: builder.id(), variant: variant, root: builder.id(), name: name, icon: icon, summary: summary, rank: .first)
    switch self {
    case .meetingNotes: buildMeetingNotes(&template, &builder)
    case .dailyJournal: buildDailyJournal(&template, &builder, on: today)
    case .weeklyReview: buildWeeklyReview(template, &builder)
    case .projectPlan: buildProjectPlan(&template, &builder)
    case .taskTracker: template = buildTaskTracker(template, &builder)
    case .readingList: template = buildReadingList(template, &builder)
    case .habitTracker: template = buildHabitTracker(template, &builder)
    case .decisionRecord: buildDecisionRecord(&template, &builder)
    case .tripPlan: buildTripPlan(&template, &builder)
    case .recipe: buildRecipe(&template, &builder)
    }
    return template
  }
}

extension GalleryTemplate {
  private func buildMeetingNotes(_ template: inout TemplateRecord, _ builder: inout TemplateBuilder) {
    let kinds = ["Team", "One-on-one", "Client"]
    template.form = [
      FormField(key: "title", label: "What is the meeting about?", required: true),
      FormField(key: "meeting_date", label: "When is it?", type: .date, required: true, defaultText: "{{today}}"),
      FormField(key: "attendees", label: "Who is there?"),
      FormField(key: "kind", label: "What kind of meeting is it?", type: .choice, choices: kinds, defaultText: kinds[0]),
    ]
    builder.add(
      template.root, "{{title}}", icon: icon, in: .template(template.id),
      [
        builder.callout("calendar", .blue, .bold("When: ") + "{{meeting_date}}\n" + .bold("Who: ") + "{{attendees|default:Everyone on the team}}"),
        builder.section(
          TemplateCondition(key: "kind", .equals, kinds[1]),
          [builder.heading("Check-in")] + builder.bullets("How are things going?", "What is in the way?", "Feedback in both directions")),
        builder.heading("Agenda"),
      ] + builder.numbers("", "") + [
        builder.heading("Notes"),
        builder.text(),
        builder.section(
          TemplateCondition(key: "kind", .equals, kinds[2]), [builder.heading("What the client asked for")] + builder.bullets("")),
        builder.heading("Decisions"),
      ] + builder.bullets("") + [builder.heading("Action items")] + builder.todos("Send these notes to {{attendees|default:everyone}}", ""))
  }

  private func buildDailyJournal(_ template: inout TemplateRecord, _ builder: inout TemplateBuilder, on today: CivilDate) {
    let folder: PageID = builder.id()
    template.recurrence = RecurrenceRule(.daily, start: today)
    template.destination = folder
    builder.add(folder, "Journal", icon: icon, variant: .folder, in: .workspace)
    builder.add(
      template.root, "{{today|EEEE, MMMM d}}", icon: icon, in: .template(template.id),
      [builder.heading("Today I want to")] + builder.todos("", "", "") + [
        builder.heading("What happened"),
        builder.text(),
        builder.heading("Grateful for"),
      ] + builder.bullets("") + [builder.block(.toggle, "For tomorrow, {{date:+1d|EEEE}}", builder.todos(""))])
  }

  private func buildWeeklyReview(_ template: TemplateRecord, _ builder: inout TemplateBuilder) {
    builder.add(
      template.root, "Week {{week}}, {{today|YYYY}}", icon: icon, in: .template(template.id),
      [
        builder.callout("clock", .teal, "Twenty minutes are enough. Written on {{today}}."),
        builder.columns(
          [builder.heading("Went well")] + builder.bullets("", ""), [builder.heading("Was hard")] + builder.bullets("", "")),
        builder.heading("Tidy up"),
      ] + builder.todos("Empty the inbox", "Close or move tasks that are past due", "Look at the calendar until {{date:+2w}}") + [
        builder.heading("Next week matters most")
      ] + builder.numbers("", "", ""))
  }

  private func buildProjectPlan(_ template: inout TemplateRecord, _ builder: inout TemplateBuilder) {
    template.form = [
      FormField(key: "title", label: "What is the project called?", required: true),
      FormField(key: "goal", label: "What is different when it is done?", type: .longText),
      FormField(key: "starts", label: "When does it start?", type: .date, defaultText: "{{today}}"),
      FormField(key: "has_budget", label: "Does it have a budget?", type: .toggle, defaultText: "false"),
    ]
    let tasks = TaskColumns(&builder)
    builder.add(
      template.root, "{{title}}", icon: icon, in: .template(template.id),
      [
        builder.block(.quote, "{{goal|default:The goal in one sentence.}}"),
        builder.text(.bold("Starts: ") + "{{starts}}"),
        builder.heading("Scope"),
        builder.columns(
          [builder.block(.heading3, "Part of it")] + builder.bullets("", ""), [builder.block(.heading3, "Not part of it")] + builder.bullets("")),
        builder.section(
          TemplateCondition(key: "has_budget", .equals, "true"),
          [builder.heading("Budget"), builder.table([["Item", "Planned", "Spent"], ["", "", ""], ["Total", "", ""]])]),
        builder.heading("Tasks"),
        builder.view(tasks.board, of: tasks.database),
        builder.heading("Risks"),
      ] + builder.bullets("What could go wrong, and what would you do then?"))
    builder.add(tasks.database, "Tasks", icon: .symbol("checklist", .green), in: .page(template.root))
    builder.add(
      rows: [
        ("Agree on the goal and the scope", [tasks.status: .option(tasks.states[1]), tasks.due: .text("{{starts:+3d}}")]),
        ("Write down the first steps", [tasks.status: .option(tasks.states[0]), tasks.due: .text("{{starts:+1w}}")]),
      ], to: tasks.database)
  }

  private func buildTaskTracker(_ template: TemplateRecord, _ builder: inout TemplateBuilder) -> TemplateRecord {
    let tasks = TaskColumns(&builder)
    builder.add(tasks.database, "Tasks", icon: icon, in: .template(template.id))
    builder.add(
      rows: [
        ("Drag me to In progress on the board", [tasks.status: .option(tasks.states[0]), tasks.priority: .option(tasks.priorities[1]), tasks.due: .text("{{today}}")]),
        ("Give me another day in the calendar", [tasks.status: .option(tasks.states[1]), tasks.due: .text("{{date:+2d}}")]),
      ], to: tasks.database)
    return template.rooted(at: tasks.database.id)
  }

  private func buildReadingList(_ template: TemplateRecord, _ builder: inout TemplateBuilder) -> TemplateRecord {
    var books = DatabaseBuilder(builder)
    let author = books.property("Author", .text)
    let (status, states) = books.choices("Status", .status, [("Want to read", .gray, .todo), ("Reading", .blue, .active), ("Finished", .green, .done)])
    _ = books.choices("Rating", .select, [("Loved it", .pink, nil), ("Liked it", .yellow, nil), ("Not for me", .gray, nil)])
    let finished = books.property("Finished", .date)
    books.view("Shelf", .board, by: status)
    books.view("All Books", .table)
    books.view("Finished", .list, sorted: [SortRule(.property(finished), ascending: false)]) { view in
      view.filter = .condition(FilterCondition(.property(status), .equals, .options([states[2]])))
    }
    builder.add(books, "Reading List", icon: icon, in: .template(template.id))
    builder.add(rows: [("Middlemarch", [author: .text("George Eliot"), status: .option(states[0])])], to: books)
    return template.rooted(at: books.id)
  }

  private func buildHabitTracker(_ template: TemplateRecord, _ builder: inout TemplateBuilder) -> TemplateRecord {
    var days = DatabaseBuilder(builder)
    let date = days.property("Date", .date)
    for habit in ["Move", "Read", "Drink water", "In bed by eleven"] { _ = days.property(habit, .checkbox) }
    let newestFirst = [SortRule(.property(date), ascending: false)]
    days.view("Days", .table, sorted: newestFirst) { view in
      let habits = view.columns.compactMap { $0.field == .title || $0.field == .property(date) ? nil : $0.field }
      view.options.calculations = Dictionary(uniqueKeysWithValues: habits.map { ($0, RollupFunction.percentChecked) })
    }
    days.view("Calendar", .calendar, on: date)
    builder.add(days, "Habits", icon: icon, in: .template(template.id))
    builder.add(rows: [("{{today|EEEE, MMMM d}}", [date: .text("{{today}}")])], to: days)
    // New rows are named and dated by a template of their own, which can be set to repeat every day.
    let row = TemplateRecord(id: builder.id(), variant: .page, root: builder.id(), database: days.id, name: "Day", icon: .symbol("sun.max", .yellow), rank: .first)
    builder.add(row.root, "{{today|EEEE, MMMM d}}", in: .template(row.id), cells: [date: .text("{{today}}")])
    builder.add(row)
    builder.setDefault(row.id, forRowsOf: days.id)
    return template.rooted(at: days.id)
  }

  private func buildDecisionRecord(_ template: inout TemplateRecord, _ builder: inout TemplateBuilder) {
    let states = ["Proposed", "Decided", "Replaced"]
    template.form = [
      FormField(key: "title", label: "What has to be decided?", required: true),
      FormField(key: "status", label: "Where does it stand?", type: .choice, choices: states, defaultText: states[0]),
      FormField(key: "deciders", label: "Who decides?"),
    ]
    builder.add(
      template.root, "{{title}}", icon: icon, in: .template(template.id),
      [
        builder.callout(
          "signpost.right", .yellow, .bold("{{status}}") + " on {{today}}, decided by {{deciders|default:me}}"),
        builder.heading("Why this comes up"),
        builder.text(),
        builder.heading("Options"),
        builder.table([["Option", "Speaks for it", "Speaks against it"], ["", "", ""], ["", "", ""]]),
        builder.section(TemplateCondition(key: "status", .notEquals, states[0]), [builder.heading("Decision"), builder.text()]),
        builder.section(TemplateCondition(key: "status", .equals, states[2]), [builder.text(.bold("Replaced by: "))]),
        builder.heading("What follows from it"),
      ] + builder.bullets("") + [builder.text(.italic("Look at it again on ") + "{{date:+6m}}.")])
  }

  private func buildTripPlan(_ template: inout TemplateRecord, _ builder: inout TemplateBuilder) {
    template.form = [
      FormField(key: "place", label: "Where are you going?", required: true),
      FormField(key: "leaves", label: "When do you leave?", type: .date),
      FormField(key: "abroad", label: "Is it in another country?", type: .toggle),
    ]
    builder.add(
      template.root, "Trip to {{place}}", icon: icon, cover: .blue, in: .template(template.id),
      [
        builder.callout("calendar", .blue, .bold("Leaving: ") + "{{leaves|default:not booked yet}}"),
        builder.heading("Bookings"),
        builder.table([["What", "When", "Confirmation"], ["Getting there", "{{leaves}}", ""], ["Staying at", "", ""], ["Getting back", "", ""]]),
        builder.section(
          TemplateCondition(key: "abroad", .equals, "true"),
          [builder.heading("Papers")] + builder.todos("Passport is valid for another six months", "Visa", "Travel insurance", "Money for {{place}}")),
        builder.heading("Days"),
        builder.block(.toggle, "Day 1 {{leaves|EEEE}}", builder.bullets("")),
        builder.block(.toggle, "Day 2 {{leaves:+1d|EEEE}}", builder.bullets("")),
        builder.heading("Packing"),
        builder.columns(
          [builder.block(.heading3, "Clothes")] + builder.todos("Shirts", "Something warm", "Comfortable shoes"),
          [builder.block(.heading3, "Everything else")] + builder.todos("Chargers", "Toothbrush", "Medicine")),
        builder.heading("Places to see in {{place}}"),
      ] + builder.bullets(""))
  }

  private func buildRecipe(_ template: inout TemplateRecord, _ builder: inout TemplateBuilder) {
    template.form = [
      FormField(key: "title", label: "What is the dish called?", required: true),
      FormField(key: "servings", label: "How many does it serve?", type: .number, defaultText: "4"),
      FormField(key: "source", label: "Where is it from?", help: "A link, a book or a person"),
    ]
    builder.add(
      template.root, "{{title}}", icon: icon, in: .template(template.id),
      [
        builder.text(.bold("Serves: ") + "{{servings}}"),
        builder.section(TemplateCondition(key: "source", .isAnswered), [builder.text(.bold("From: ") + "{{source}}")]),
        builder.columns(
          [builder.heading("Ingredients")] + builder.todos("", "", ""), [builder.heading("Steps")] + builder.numbers("", "", "")),
        builder.heading("Notes for next time"),
        builder.text(),
      ])
  }
}

/// A list of tasks as the project plan, the task tracker and the starter have it.
struct TaskColumns {
  let database: DatabaseBuilder
  let status: PropertyID
  /// To do, in progress and done.
  let states: [OptionID]
  let priority: PropertyID
  /// High, medium and low.
  let priorities: [OptionID]
  let due: PropertyID
  let board: ViewID

  init(_ builder: inout TemplateBuilder) {
    var database = DatabaseBuilder(builder)
    (status, states) = database.choices("Status", .status, [("To do", .gray, .todo), ("In progress", .blue, .active), ("Done", .green, .done)])
    (priority, priorities) = database.choices("Priority", .select, [("High", .red, nil), ("Medium", .yellow, nil), ("Low", .gray, nil)])
    due = database.property("Due", .date)
    database.view("All Tasks", .table, sorted: [SortRule(.property(due))])
    board = database.view("Board", .board, by: status)
    database.view("Calendar", .calendar, on: due)
    self.database = database
  }
}

extension TemplateRecord {
  fileprivate func rooted(at root: PageID) -> TemplateRecord {
    TemplateRecord(id: id, variant: variant.known ?? .page, root: root, name: name, icon: icon, summary: summary, form: form, recurrence: recurrence, rank: rank)
  }
}
