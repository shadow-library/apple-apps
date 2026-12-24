import Foundation
import ShadowCore
import Synchronization
import Testing

@testable import FolioCore

/// Names, contents and moments that files and folders do not take well.
@Suite("Round trip at the edges", TestTimeLimit.standard)
struct OddRoundTripTests {
  private static let titles = [
    "Same", "Same", "same", "Séance", "Se\u{301}ance", "Seance", "Attachments", "folio.json", "index", "", "../up", "..", ".hidden", "CON", "nul.txt", "__MACOSX",
    "a/b\\c:d*e?f\"g<h>i|j",
    "Notes.md", "Notes", " spaces around ", "two  spaces", "trailing dot.", "שלום, עולם", "مرحبا بالعالم 2026", "\u{202E}turned", "👩‍👩‍👧‍👦 🏳️‍🌈 🇩🇪", "日本語のページ", "%2F%20", "#1 [x](y) ![z]",
    "- [ ] * _a_ `b`",
    "---", "title: x", "\"quoted\" 'it'", "tab\tand\u{7}bell", "\u{200B}", "\u{FEFF}mark", "e\u{301}\u{302}\u{303}", String(repeating: "é", count: 400),
    String(repeating: "é", count: 400) + "x",
    String(repeating: "👨‍👩‍👧", count: 60), String(repeating: "long ", count: 200),
  ].map(PageTitle.oneLine)

  /// Named oddly, and once more with a line added to every file, so that each is put together from what the file and the record say.
  @Test(arguments: Trip.Way.allCases, [false, true]) func shouldKeepEveryName(_ way: Trip.Way, isChanged: Bool) async throws {
    let desk = try TestDesk()
    var pages = [PageID]()
    for title in Self.titles { pages.append(try await desk.addPage(title, [BlockBranch(.text(.paragraph, "In \(title.debugDescription)"))])) }
    for page in pages { try await desk.addPage("Inside", in: .page(page)) }
    let folder = try await desk.addPage("ש/ל", variant: .folder)
    for title in Self.titles { pages.append(try await desk.addPage(title, in: .page(folder))) }
    let database = try await desk.newDatabase("Table: \"ü\"/💥")
    let notes = try await desk.databases.addProperty(PropertyDraft("n:o, \"t\"\u{301} 🗒", .text), to: database)
    let labels = try await desk.databases.addProperty(PropertyDraft("ת", .multiSelect), to: database)
    let options = [try await desk.databases.addOption(OptionDraft("a, b"), to: labels), try await desk.databases.addOption(OptionDraft("- c: \"d\""), to: labels)]
    for title in Self.titles {
      pages.append(try await desk.databases.addRow(to: database, title: title, cells: [notes: .words("=1+1, \"\(title.count)\"\n\(title)"), labels: .options(options)]))
    }
    let (all, files) = (pages, try await desk.workspace.addFile(Data("x".utf8), name: "‏שם/קובץ:1?.PNG", type: "public.png"))
    try await desk.write(
      all.map { page in BlockBranch(Block(.paragraph, RichText([InlineSpan("To "), InlineSpan("it", InlineStyle(target: .page(page)))]))) } + [
        BlockBranch(.with(.image) { $0.file = files })
      ], on: pages[0])
    try await desk.change(all[2]) { $0.summary = " Two\nlines: \"x\"\n\n- מה? 🗒 " }
    for tag in ["דג", "a, b", "- x: y", "\"q\"", "🏷", "hash#", "true", "2026"] {
      desk.advance(by: 1)
      try await desk.tag(pages[1], [tag])
    }

    var trip = try await Trip(desk)
    // On disk the files have to be apart as well where upper and lower case are one, and names are put together from marks.
    let paths = trip.files.keys.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    #expect(Set(paths).count == paths.count)
    var wanted = try await WorkspaceText(desk)
    if isChanged {
      for (path, data) in trip.files where path.hasSuffix(".md") { trip.files[path] = data + Data("\nAnd more.\n".utf8) }
      let written = Set(try trip.export.sidecar().items.filter { $0.path != nil }.map(\.page.title))
      wanted.append(#"paragraph "And more.""#) { name, title in written.contains(title) }
    }
    let (content, text) = try await trip.bring(way)
    #expect(content.warnings == [])
    expectNone(wanted.differences(to: text))
  }

  /// Without the record the names that files can have are the titles in them.
  @Test func shouldKeepNamesWithoutTheRecord() async throws {
    let desk = try TestDesk()
    let titles = Self.titles.filter { !$0.isEmpty && $0 != "\u{200B}" }
    for title in titles { try await desk.addPage(title, [BlockBranch(.text(.paragraph, "Text"))]) }
    var trip = try await Trip(desk)
    trip.files["folio.json"] = nil
    let (content, _) = try await trip.bring()
    #expect(content.warnings == [])
    // White space around a title and what no line shows cannot be written.
    func plain(_ title: String) -> String { title.withoutControls.replacing("\u{FEFF}", with: "").trimmingCharacters(in: .whitespaces) }
    let (wanted, found) = (titles.map(plain).sorted(), content.bundle.pages.values.map { plain($0.page.title) }.sorted())
    expectNone(zip(wanted, found).filter { $0 != $1 }.map { "\($0.debugDescription) is \($1.debugDescription)" })
    #expect(wanted.count == found.count)
  }

  /// What is written right to left, and marks and emoji, stand beside changes as they were.
  @Test func shouldTakeChangesInEveryScript() async throws {
    let desk = try TestDesk()
    let red = InlineStyle(marks: .bold, color: .red)
    let page = try await desk.addPage(
      "שלום",
      [
        BlockBranch(Block(.paragraph, RichText([InlineSpan("שלום "), InlineSpan("עולם", red), InlineSpan(" 👩‍👩‍👧 סוף")]))),
        BlockBranch(Block(.bulleted, RichText([InlineSpan("Cafe\u{301} "), InlineSpan("été", red), InlineSpan(" 🇩🇪🇫🇷")]))),
        BlockBranch(.with(.paragraph, RichText("日本語の文です。")) { $0.color = .blue }),
      ])
    // One page alone would be one file, without a record.
    try await desk.addPage("Other")
    var trip = try await Trip(desk)
    let path = "שלום.md"
    try trip.edit(path, "👩‍👩‍👧 סוף", to: "👩‍👩‍👧‍👦 סוף טוב")
    try trip.edit(path, " 🇩🇪🇫🇷", to: " 🇩🇪🇮🇹")
    try trip.edit(path, "日本語の文です。", to: "日本語の長い文です。")
    let (content, text) = try await trip.bring()
    #expect(content.warnings == [])
    try await desk.edit(page) { tree in
      let ids = tree.roots
      tree.update(ids[0]) { $0.text = RichText([InlineSpan("שלום "), InlineSpan("עולם", red), InlineSpan(" 👩‍👩‍👧‍👦 סוף טוב")]) }
      tree.update(ids[1]) { $0.text = RichText([InlineSpan("Cafe\u{301} "), InlineSpan("été", red), InlineSpan(" 🇩🇪🇮🇹")]) }
      tree.update(ids[2]) { $0.text = RichText("日本語の長い文です。") }
    }
    expectNone(try await WorkspaceText(desk).differences(to: text))
  }

  /// Notes, tables, web pages and archives a page keeps as files are no pages of their own, under other names either.
  @Test(arguments: Trip.Way.allCases) func shouldKeepAttachmentsThatCouldBePages(_ way: Trip.Way) async throws {
    let desk = try TestDesk()
    let folder = try ArchiveFolder()
    let archive = try Data(contentsOf: try folder.write("Old.zip") { try $0.add(Data("# Old".utf8), as: "Old.md") })
    var files = [FileReference]()
    let contents: [(String, Data)] = [
      ("Notes.txt", Data("Notes".utf8)), ("Read me.md", Data("# Read me\n\nPlease".utf8)), ("Table.csv", Data("A,B\n1,2\n".utf8)),
      ("Site.html", Data("<h1>Site</h1><p>Words</p>".utf8)),
      ("Old.zip", archive), ("folio.json", Data("{}".utf8)), (".env", Data("KEY".utf8)), ("Thumbs.db", Data("db".utf8)), ("index.html", Data("<p>Index</p>".utf8)),
    ]
    for (name, data) in contents {
      files.append(try await desk.workspace.addFile(data, name: name, type: FileType.identifier(ofSuffix: FileType.suffix(of: name)) ?? FileType.data))
    }
    let database = try await desk.newDatabase("Table")
    let papers = try await desk.databases.addProperty(PropertyDraft("Papers", .files), to: database)
    _ = try await desk.databases.addRow(to: database, title: "Row", cells: [papers: .files(Array(files.suffix(3)))])
    try await desk.addPage("Page", files.map { file in BlockBranch(.with(.file) { $0.file = file }) })

    var trip = try await Trip(desk)
    let (content, text) = try await trip.bring(way)
    #expect(content.warnings == [])
    expectNone(try await WorkspaceText(desk).differences(to: text))

    for name in trip.files.keys.sorted() where name.hasPrefix("Attachments/") && !name.hasSuffix("/") {
      trip.move(name, to: name.replacing("Attachments/", with: "Attachments/My "))
    }
    let (moved, again) = try await trip.bring(way)
    #expect(moved.warnings == [])
    expectNone(try await WorkspaceText(desk).differences(to: again))
  }

  /// No program takes a file with a zero in it for text.
  @Test(arguments: [ExportFormat.markdown, .html, .csv]) func shouldWriteFilesThatCanBeRead(_ format: ExportFormat) async throws {
    let desk = try TestDesk()
    try await desk.addPage("Page", [BlockBranch(.text(.paragraph, "Be\u{0}fore\u{7}")), BlockBranch(.text(.code, "a\u{0}b"))])
    let database = try await desk.newDatabase("Table")
    let notes = try await desk.databases.addProperty(PropertyDraft("No\u{0}tes", .text), to: database)
    _ = try await desk.databases.addRow(to: database, title: "Row", cells: [notes: .words("x\u{0}y")])
    let trip = try await Trip(desk, as: format)
    let (content, text) = try await trip.bring()
    #expect(content.warnings.filter { !$0.hasPrefix("skipped_file ") } == [])
    #expect(content.warnings(.unreadableFile).isEmpty)
    if format == .markdown { expectNone(try await WorkspaceText(desk).differences(to: text)) }
    if format == .html {
      let words = try content.page("Page").blocks.branches.map(\.block.text.plain)
      #expect(words == ["Before", "ab"])
    }
  }

  /// A page that was a row still has the values it had, which show again when it is put back.
  @Test func shouldKeepTheValuesOfAPageThatIsNoRow() async throws {
    let desk = try TestDesk()
    let (first, second) = (try await desk.newDatabase("First"), try await desk.newDatabase("Second"))
    let (size, stage) = (
      try await desk.databases.addProperty(PropertyDraft("Size", .number), to: first), try await desk.databases.addProperty(PropertyDraft("Stage", .select), to: second)
    )
    let done = try await desk.databases.addOption(OptionDraft("Done"), to: stage)
    let (out, moved) = (
      try await desk.databases.addRow(to: first, title: "Out", cells: [size: .number(3)]), try await desk.databases.addRow(to: first, title: "Moved", cells: [size: .number(4)])
    )
    let file = try await desk.workspace.addFile(Data("x".utf8), name: "Spare.txt", type: "public.plain-text")
    let papers = try await desk.databases.addProperty(PropertyDraft("Papers", .files), to: second)
    let last = try await desk.databases.addRow(to: second, title: "Last", cells: [stage: .option(done), papers: .files([file])])
    try await PageWrites(desk.workspace).move([out, last], to: .workspace)
    try await PageWrites(desk.workspace).move([moved], to: .database(second))
    let (content, text) = try await (try await Trip(desk)).bring()
    #expect(content.warnings == [])
    let wanted = try await WorkspaceText(desk)
    #expect(wanted.pages.flatMap(\.lines).count { $0.hasPrefix("cell ") } == 4)
    expectNone(wanted.differences(to: text))
  }

  /// Blocks that stand on several pages belong to the workspace. There the pages go on showing them; elsewhere their words come along.
  @Test func shouldKeepSyncedBlocksWhereTheyAre() async throws {
    let desk = try TestDesk()
    let terms = try await desk.addReusable("Terms", ["Thirty days", "Net"])
    let page = try await desk.addPage(
      "Offer", [BlockBranch(.text(.paragraph, "Before")), BlockBranch(.with(.synced) { $0.template = terms.id }), BlockBranch(.text(.paragraph, "After"))])
    try await desk.addPage("Other")
    let trip = try await Trip(desk)

    let folder = try ArchiveFolder()
    let archive = try folder.write("Workspace.zip") { writer in for (path, data) in trip.files.sorted(by: { $0.key < $1.key }) { try writer.add(data, as: path) } }
    let importer = Importer(desk.workspace)
    let plan = try await importer.plan([archive])
    #expect(plan.warnings == [])
    let copy = try #require(try await importer.apply(plan).roots.first)
    #expect(copy != page)
    #expect(try await desk.blocks(of: copy).branches.map(\.block.attributes.template) == [nil, terms.id, nil])

    let (content, _) = try await trip.bring()
    #expect(content.lines(try content.page("Offer")) == ["paragraph Before", "paragraph Thirty days", "paragraph Net", "paragraph After"])
    #expect(content.warnings == [])
  }

  // Stops.

  private static func names(in folder: URL) -> [String] { ((try? FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).sorted() }

  /// Stops the work it is called in.
  private static func cancel() { withUnsafeCurrentTask { $0?.cancel() } }

  @Test(arguments: ExportFormat.allCases) func shouldLeaveNothingOfAStoppedExport(_ format: ExportFormat) async throws {
    let desk = try await WholeWorkspace.make().desk
    let folder = try ArchiveFolder()
    let exporter = desk.exporter()
    func clear() throws { for name in folder.names { try FileManager.default.removeItem(at: folder.url.appending(path: name)) } }
    /// Exports in a task of its own and gives the number of its steps, one of which stops it.
    func steps(stop: Int?) async throws -> Int {
      let count = Mutex(0)
      let work = Task {
        _ = try await exporter.export(.workspace, as: format, to: folder.url, fetching: nil) { _ in
          let step = count.withLock { count in
            count += 1
            return count
          }
          if step == stop { Self.cancel() }
        }
      }
      try await work.value
      return count.withLock { $0 }
    }
    let count = try await steps(stop: nil)
    #expect(count > 2)
    try clear()
    for stop in Set([1, 2, count / 2]).sorted() {
      #expect(await reason { _ = try await steps(stop: stop) } == .backupCancelled)
      #expect(folder.names == [])
    }
  }

  @Test func shouldLeaveNothingOfAStoppedImport() async throws {
    let trip = try await Trip(try await WholeWorkspace.make().desk)
    var desk = try ImportDesk(seed: 9)
    desk.importer.partRecords = 30
    let archive = try desk.zip(trip.files, as: "Workspace.zip")
    let importer = desk.importer
    let workspace = desk.desk.workspace
    let before = Self.names(in: desk.desk.directory)
    let plan = try await importer.plan([archive])
    for stop in [0, 1, 8, 15] {
      let work = Task { _ = try await importer.apply(plan) { step in if step.completed >= stop { Self.cancel() } } }
      #expect(await reason { try await work.value } == .importCancelled)
      #expect(try await workspace.read { reads in try reads.all(PageRecord.self).isEmpty && reads.tags().isEmpty })
      #expect(try await workspace.read { reads in try reads.all(BlockRecord.self).isEmpty && reads.all(PropertyRecord.self).isEmpty })
      #expect(try await importer.cleanUp() == 0)
    }
    // Neither a file of its own nor a page is left, and the same plan can still come in.
    #expect(Self.names(in: desk.desk.directory).filter { !before.contains($0) && !$0.contains("blobs") } == [])
    let outcome = try await importer.apply(plan)
    expectNone(try await WorkspaceText(trip.source).differences(to: WorkspaceText(desk.desk, outcome.roots)))
  }
}
