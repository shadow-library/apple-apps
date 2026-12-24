import Foundation
import ShadowCore
import Testing

@testable import FolioCore

/// Exported as Markdown and imported again, into an empty workspace, with or without somebody else's work on the files in between.
@Suite("Round trip", TestTimeLimit.standard)
struct RoundTripTests {
  /// The workspace the files came from is given the same change as the files, or `change` tells it.
  private static func compare(_ trip: Trip, _ found: WorkspaceText, _ location: SourceLocation = #_sourceLocation, _ change: (inout WorkspaceText) -> Void = { _ in }) async throws
  {
    var wanted = try await WorkspaceText(trip.source)
    change(&wanted)
    expectNone(wanted.differences(to: found), location)
  }

  @Test(arguments: Trip.Way.allCases) func shouldBringEverythingBack(_ way: Trip.Way) async throws {
    let trip = try await Trip(try await WholeWorkspace.make().desk)
    let (content, text) = try await trip.bring(way)
    #expect(content.warnings == [])
    #expect(content.plan.origin == .folio)
    #expect(content.plan.suggestedTitle == "Workspace")
    try await Self.compare(trip, text)
    // Only what is in no export is told as lost.
    #expect(trip.export.result.warnings.filter { !$0.isKeptForImport }.map(\.code) == [.templatesLeftOut])
  }

  // Changed files.

  /// The words of the file win, and whatever it has no word for stays: colors, widths, dates, views, icons.
  @Test func shouldTakeTheWordsOfAChangedFile() async throws {
    var trip = try await Trip(try await WholeWorkspace.make().desk)
    try trip.edit("Home.md", " by Mar 9, 2026, red", to: " until Mar 9, 2026, red")
    try trip.edit("Home.md", "- [x] Done", to: "- [ ] Done\n\nA *new* line")
    try trip.edit("Home.md", "1. One\n   1. Inner\n2. Two\n", to: "1. One\n2. Two\n")
    try trip.edit("Home/Guide- Start - Here.md", "## First Steps!", to: "Words before.\n\n## First Steps!")
    try trip.edit("Home/Tasks/Write, quoted.md", "The row's text.", to: "The text of the row.")
    try trip.edit("Every block.md", "green, ==lit==", to: "green, very ==lit==")
    try trip.edit("Every block.md", "Indented\n\nColored\n", to: "Indented\n\nStill colored\n\nAnother\n")
    try trip.edit("Every block.md", "- [ ] Open\n", to: "- [x] Open\n")
    try trip.edit("Every block.md", "> Mind\n", to: "> Mind the gap\n")
    try trip.edit("Every block.md", "let a =", to: "let b =")
    try trip.edit("Every block.md", "| **a** | two<br>lines |", to: "| **a** | three<br>lines |")
    try trip.edit("Every block.md", "The report", to: "A report")
    try trip.edit("Every block.md", "Only for clients", to: "Only for clients and friends")
    let (content, text) = try await trip.bring()
    #expect(content.warnings == [])
    try await Self.compare(trip, text) { wanted in
      let home = "/Home"
      wanted.replace(
        #"paragraph "See "{to /Home/Guide: Start / Here}" and "{to /Home/Guide: Start / Here#0}" by "{on 2026-03-09}", ""red"{color red}"#, in: home,
        with: #"paragraph "See "{to /Home/Guide: Start / Here}" and "{to /Home/Guide: Start / Here#1}" until "{on 2026-03-09}", ""red"{color red}"#)
      wanted.replace(#"todo+ "Done""#, in: home, with: #"todo "Done""#, #"paragraph "A ""new"{2}" line""#)
      wanted.replace(#"  numbered "Inner""#, in: home)
      wanted.replace(#"heading_2 "First Steps!""#, in: "/Home/Guide: Start / Here", with: #"paragraph "Words before.""#, #"heading_2 "First Steps!""#)
      wanted.replace(#"paragraph "The row\'s text.""#, in: #"/Home/Tasks/Write, "quoted""#, with: #"paragraph "The text of the row.""#)
      let blocks = "/Every block"
      wanted.edit { name, line in name == blocks ? line.replacing(#"{color green}", ""lit""#, with: #"{color green}", very ""lit""#) : line }
      wanted.replace(#"  paragraph {"color":"red"} "Colored""#, in: blocks, with: #"  paragraph {"color":"red"} "Still colored""#, #"  paragraph "Another""#)
      wanted.replace(#"todo {"color":"blue"} "Open""#, in: blocks, with: #"todo+ {"color":"blue"} "Open""#)
      wanted.edit { name, line in name == blocks ? line.replacing(#"}} "Mind""#, with: #"}} "Mind the gap""#).replacing("let a =", with: "let b =") : line }
      wanted.edit { name, line in name == blocks ? line.replacing(#""two\nlines"{color red}"#, with: #""three\nlines"{color red}"#).replacing("The report", with: "A report") : line
      }
      wanted.replace(#"  paragraph "Only for clients""#, in: blocks, with: #"  paragraph "Only for clients and friends""#)
    }
  }

  @Test func shouldTakeWhatTheHeadOfAFileSays() async throws {
    let whole = try await WholeWorkspace.make()
    let (desk, rich) = (whole.desk, whole.rich)
    var trip = try await Trip(desk)
    try trip.edit("Home.md", "title: Home", to: "title: House")
    try trip.edit("Home.md", "icon: 🏠", to: "icon: 🚀")
    try trip.edit("Home.md", "  - work\n", to: "  - brand new\n")
    try trip.edit("Home.md", "summary: \"Where it: all starts\"\n", to: "")
    // An editor that hides the front matter shows only the heading.
    try trip.edit("Archive/Old Notes.md", "# Old Notes", to: "# Older Notes")
    try trip.edit("Every block.md", "created: 2026-03-09T09:00", to: "created: 2020-01-02T03:04\ntags: [work]")
    let (content, text) = try await trip.bring()
    #expect(content.warnings == [])

    try await desk.change(rich.home) { ($0.title, $0.icon, $0.summary) = ("House", .emoji("🚀"), "") }
    try await desk.change(rich.inFolder) { $0.title = "Older Notes" }
    let tags = try await desk.workspace.read { reads in try reads.tags() }
    for tag in tags { try await TagWrites(desk.workspace).remove(tag.id, from: [rich.home]) }
    try await desk.tag(rich.home, ["brand new", "two words"])
    try await desk.tag(whole.blocks, ["work"])
    try await Self.compare(trip, text) { wanted in
      wanted.edit { name, line in
        name == "/Every block" ? line.replacing("\"created_at\":1773046803000", with: "\"created_at\":1577934240000,\"edited_at\":1773046803000") : line
      }
    }
  }

  /// A row's values stand in its own file and in the table, and either can be changed.
  @Test func shouldTakeTheValuesThatWereChanged() async throws {
    let whole = try await WholeWorkspace.make()
    let (desk, rich, tasks) = (whole.desk, whole.rich, whole.tasks)
    var trip = try await Trip(desk)
    let row = "Home/Tasks/Write, quoted.md"
    try trip.edit(row, "Points: 2.5", to: "Points: 7")
    try trip.edit(row, "  - Work\n  - Home\n", to: "  - Home\n  - Garden\n")
    try trip.edit(row, "Status: Doing", to: "Status: Done")
    try trip.edit("Home/Tasks.csv", "Read,,1,,,To Do,,No,,", to: "Read,Soon,1,Low,,To Do,2026-04-01/2026-04-03,Yes,\"Ada, Grace, \"\"Amazing\"\" Hopper\",")
    try trip.edit("Home/Tasks.csv", ",1234.5,", to: ",99,")
    try trip.edit("Home/Tasks.csv", ",+49 30 1234,", to: ",,")
    let (content, text) = try await trip.bring()
    #expect(content.warnings == [])

    let (writes, plan, grace) = (desk.databases, try await whole.page("Plan"), try await whole.page("Grace, \"Amazing\" Hopper"))
    let garden = try await writes.addOption(OptionDraft("Garden"), to: tasks.labels)
    _ = try await writes.set(.number(7), of: .property(tasks.points), in: [rich.write])
    _ = try await writes.set(.options([tasks.labelOptions[0], garden]), of: .property(tasks.labels), in: [rich.write])
    _ = try await writes.set(.option(tasks.statuses[2]), of: .property(tasks.status), in: [rich.write])
    _ = try await writes.set(.words("Soon"), of: .property(tasks.notes), in: [rich.plain])
    _ = try await writes.set(.option(tasks.priorities[0]), of: .property(tasks.priority), in: [rich.plain])
    let days = DateValue(CivilDate(year: 2026, month: 4, day: 1) ?? DatabaseDay.today, end: CivilDate(year: 2026, month: 4, day: 3))
    _ = try await writes.set(.date(days), of: .property(tasks.due), in: [rich.plain])
    _ = try await writes.set(.checkbox(true), of: .property(tasks.isUrgent), in: [rich.plain])
    _ = try await writes.set(.relation([rich.ada, grace]), of: .property(rich.relation), in: [rich.plain])
    _ = try await writes.set(.number(99), of: .property(try await whole.property("Budget")), in: [plan])
    _ = try await writes.set(nil, of: .property(try await whole.property("Phone")), in: [plan])
    try await Self.compare(trip, text)
  }

  /// The other side of a relation, a sum and a view show what stands elsewhere.
  @Test func shouldSayWhichChangesCannotCount() async throws {
    var trip = try await Trip(try await WholeWorkspace.make().desk)
    try trip.edit("Home.md", "| Read | To Do |", to: "| Read | Done |")
    try trip.edit("People.csv", "Ada,Plan,-3", to: "Ada,Read,5")
    let (content, text) = try await trip.bring()
    #expect(content.warnings == ["changes_ignored Home.md | Tasks", "changes_ignored People.csv | Owns", "changes_ignored People.csv | Points Owned"])
    try await Self.compare(trip, text)
  }

  // Files with other names.

  /// Nothing in the files leads to the new names, as when somebody renames them in the Finder.
  @Test(arguments: Trip.Way.allCases) func shouldKnowFilesThatWereRenamed(_ way: Trip.Way) async throws {
    let whole = try await WholeWorkspace.make()
    var trip = try await Trip(whole.desk)
    trip.move("Archive/Old Notes.md", to: "Archive/Older.md")
    trip.move("Every block.md", to: "All.md")
    trip.move("Home/Tasks/Write, quoted.md", to: "Home/Tasks/Row.md")
    trip.move("Attachments/Report.pdf", to: "Attachments/Report 2.pdf")
    trip.move("People.csv", to: "Persons.csv")
    trip.moveFolder("Archive/Inner folder", to: "Archive/Inside")
    let (content, text) = try await trip.bring(way)
    #expect(content.warnings == [])

    // A page has its title in its file. A folder and a table have none but their names.
    try await whole.desk.change(whole.rich.people) { $0.title = "Persons" }
    try await whole.desk.change(try await whole.page("Inner folder")) { $0.title = "Inside" }
    try await Self.compare(trip, text)
  }

  /// Another program that renames a file writes the links to it anew.
  @Test func shouldFollowLinksThatWereWrittenAnew() async throws {
    let whole = try await WholeWorkspace.make()
    var trip = try await Trip(whole.desk)
    trip.move("Home/Guide- Start - Here.md", to: "Home/Handbook.md")
    try trip.edit("Home.md", "Home/Guide-%20Start%20-%20Here.md", to: "Home/Handbook.md")
    try trip.edit("Home/Handbook.md", "title: \"Guide: Start / Here\"", to: "title: Handbook")
    trip.move("Attachments/Sea & Sky.png", to: "Attachments/Water.png")
    for path in ["Home.md", "Every block.md"] { try trip.edit(path, "Attachments/Sea%20%26%20Sky.png", to: "Attachments/Water.png") }
    let (content, text) = try await trip.bring()
    #expect(content.warnings == [])
    try await whole.desk.change(whole.rich.guide) { $0.title = "Handbook" }
    try await Self.compare(trip, text)
  }

  @Test func shouldLeavePagesWhereTheirFilesWerePut() async throws {
    let whole = try await WholeWorkspace.make()
    let (desk, rich) = (whole.desk, whole.rich)
    var trip = try await Trip(desk)
    trip.move("Archive/Old Notes.md", to: "Home/Old Notes.md")
    trip.move("Home/Guide- Start - Here.md", to: "Archive/Guide- Start - Here.md")
    let (content, text) = try await trip.bring()
    #expect(content.warnings == [])
    try await PageWrites(desk.workspace).move([rich.inFolder], to: .page(rich.home))
    try await PageWrites(desk.workspace).move([rich.guide], to: .page(rich.folder))
    let wanted = try await WorkspaceText(desk)
    #expect(Set(wanted.names) == Set(text.names))
    for name in wanted.names { #expect(wanted[name] == text[name]) }
  }

  // Without the record.

  /// The words, the structure, the links, the tags and the files are in the files themselves; types are found again from the values.
  @Test(arguments: Trip.Way.allCases) func shouldReadTheFilesAlone(_ way: Trip.Way) async throws {
    let whole = try await WholeWorkspace.make()
    var trip = try await Trip(whole.desk)
    trip.files["folio.json"] = nil
    let (content, _) = try await trip.bring(way)
    #expect(content.warnings == [])
    #expect(
      content.outline == [
        "/Archive", "  /Inner folder", "    /Empty folder", "    Target", "  Old Notes", "Attachments", "Every block", "Home", "  Guide: Start / Here", "  #Tasks",
        "    -Write, \"quoted\"", "      Under a row", "    -Read", "    -Plan", "#People", "  -Ada", "  -Grace, \"Amazing\" Hopper", "Untitled",
      ])
    // The picture that is only an icon is named by no file.
    #expect(content.lines(try content.page("Attachments")) == ["image <File.png>"])
    #expect(
      content.columns(try content.page("Tasks")) == [
        "Notes: text", "Points: number", "Priority: text", "Labels: multi_select", "Status: text", "Due: date", "Urgent: checkbox", "People: multi_select", "Files: files",
        "Blocks: multi_select", "Blocked By: text", "Owners: text", "Double: text", "Budget: number", "Site: url", "Mail: email", "Phone: phone", "Made: date",
        "Changed: date", "Span: date",
      ])

    // Exported again, every file says what it did, but for what a type and a view add to it.
    let again = try await Trip(content.desk)
    for (path, data) in trip.files where !["Untitled.md", "Home.md", "Every block.md"].contains(path) { #expect(again.files[path] == data, "\(path)") }
    func lines(_ trip: Trip, _ path: String) throws -> [Substring] { try trip.text(path).split(separator: "\n").filter { !$0.hasPrefix("| ") } }
    for path in ["Home.md", "Every block.md"] { #expect(try lines(again, path) == lines(trip, path)) }
    #expect(try again.text("Untitled.md").contains("Without a title"))
  }
}
