import Foundation
import ShadowCore
import ShadowStore

/// What a new workspace begins with: a page that shows what pages can do, a small list of tasks and one template. Its texts are the plain American English below.
public enum StarterContent {
  /// Part of every id: raised when the content changes, so that devices with different versions of the app never mix two of them block by block.
  private static let edition = 1

  /// Adds the starter once and returns its welcome page. Nil, with nothing written, when it was added before or the workspace has pages already. Two devices that
  /// both start empty add the same pages under the same ids.
  @discardableResult
  public static func add(to workspace: FolioWorkspace) async throws(FolioError) -> PageID? {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      var settings = try reads.settings()
      guard try !settings.starterAdded && reads.pages(in: .workspace).isEmpty else { return nil }
      var count = 0
      let makeID = {
        count += 1
        return derivedID("\(FolioCore.identifier).starter", "\(edition)|\(count)")
      }
      var builder = TemplateBuilder(at: moment.millis, makeID)
      let welcome = build(with: &builder, on: moment.today)
      // A second device that adds its own copy undoes nothing that was done to the first one's.
      try transaction.stamped(as: .beforeAnyEdit("starter", "\(edition)")) { transaction in
        try BundleWriter.write(builder.bundle, at: moment.shared(), in: &transaction)
        _ = try TemplateGallery.add(.meetingNotes, at: moment.shared(), in: &transaction, makeID)
      }
      settings.starterAdded = true
      try settings.save(in: &transaction)
      return welcome
    }
  }

  private static func build(with builder: inout TemplateBuilder, on today: CivilDate) -> PageID {
    let welcome: PageID = builder.id()
    let tasks = TaskColumns(&builder)
    let ideas: PageID = builder.id()
    builder.add(
      welcome, "Welcome to Your Workspace", icon: .symbol("hand.wave", .yellow), in: .workspace,
      [
        builder.text("This page is yours to try things on. Change it, break it or throw it away."),
        builder.heading("Try these"),
      ]
        + builder.todos(
          RichText("Press ") + .code("/") + " on an empty line to add a heading, a table, an image and more",
          RichText("Type ") + .code("[]") + " and a space to start a to-do", "Drag a line by its handle, also beside another one to make columns",
          RichText("Type ") + .code("@") + " to mention a page or a date, such as " + RichText("today", InlineStyle(target: .date(DateValue(today)))),
          "Select a few words to make them " + .bold("bold") + ", " + .italic("italic") + " or a link")
        + [
          builder.heading("A page can hold"),
          builder.block(
            .toggle, "Details that fold away", [builder.text("Use the arrow to close this again. Headings can fold what is below them too.")]),
          builder.callout("lightbulb", .yellow, "Notes that stand out, in the color you like"),
          builder.columns(
            [builder.block(.heading3, "Side by side"), builder.text("Text and pictures share a row.")],
            [builder.block(.quote, "Words worth keeping in their own place.")]),
          builder.table([["Shortcut", "Makes"], [.code("#") + " and a space", "A heading"], [.code("-") + " and a space", "A list"], [.code(">") + " and a space", "A toggle"]]),
          builder.block(.code, "print(\"Code keeps its spaces\")") { $0.language = "swift" },
          builder.text("And other pages, like this one:"),
          builder.link(to: ideas),
          builder.heading("Your tasks, as a board"),
          builder.text("The same tasks are also a table and a calendar. Open any card to write in it: each one is a page of its own."),
          builder.view(tasks.board, of: tasks.database),
          builder.block(.divider),
          builder.text("When you are done here, move this page to the trash. You can always take it back."),
        ])
    builder.add(ideas, "Ideas", icon: .symbol("lightbulb", .yellow), in: .page(welcome), builder.bullets("Things to read", "Places to go", "Something to build one day"))
    builder.add(tasks.database, "Tasks", icon: .symbol("checklist", .green), in: .workspace)
    builder.add(
      rows: [
        ("Look around this workspace", [tasks.status: .option(tasks.states[1]), tasks.priority: .option(tasks.priorities[0]), tasks.due: .date(DateValue(today))]),
        ("Make a page from the Meeting Notes template", [tasks.status: .option(tasks.states[0]), tasks.due: .date(DateValue(today.adding(days: 1)))]),
        ("Set up sync in Settings to use your other devices", [tasks.status: .option(tasks.states[0]), tasks.due: .date(DateValue(today.adding(days: 3)))]),
        ("Create a workspace", [tasks.status: .option(tasks.states[2])]),
      ], to: tasks.database)
    return welcome
  }
}
