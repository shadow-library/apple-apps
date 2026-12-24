import Foundation
import ShadowCore
import ShadowSync
import Testing

@testable import FolioCore

extension ExportWords {
  static let test = ExportWords(
    untitled: "Untitled", workspace: "Workspace", pages: "Pages", name: "Name", tags: "Tags", created: "Created", edited: "Edited", yes: "Yes", no: "No",
    rows: { "\($0) of \($1) rows" })
}

/// What an export wrote, by path.
struct ExportedFiles {
  let result: ExportResult
  let entries: [String: Data]

  init(_ result: ExportResult) throws {
    self.result = result
    guard result.url.pathExtension == "zip" else {
      entries = [result.url.lastPathComponent: try Data(contentsOf: result.url)]
      return
    }
    let zip = try ZipArchive(contentsOf: result.url, maximumBytes: .max, maximumEntries: .max)
    entries = try zip.entries.mapValues { try zip.contents(of: $0, maximumBytes: .max) }
  }

  var paths: [String] { entries.keys.sorted() }
  var codes: Set<ExportWarning.Code> { Set(result.warnings.map(\.code)) }

  func data(_ path: String) throws -> Data { try #require(entries[path], "\(path) is not in \(paths)") }
  func text(_ path: String) throws -> String { String(decoding: try data(path), as: UTF8.self) }

  func sidecar() throws -> ExportSidecar {
    let data = try data(ExportSidecar.fileName)
    return try #require(ExportSidecar(data))
  }
  func warning(_ code: ExportWarning.Code) -> ExportWarning? { result.warnings.first { $0.code == code } }

  /// Everything the files say, for comparing two exports without the times of their archives.
  var words: String { paths.map { "== \($0)\n" + String(decoding: entries[$0] ?? Data(), as: UTF8.self) }.joined(separator: "\n") }
}

extension TestDesk {
  func exporter(_ formulas: FormulaCompiler? = nil, locale: Locale = Locale(identifier: "en_US")) -> Exporter {
    let moment = workspace.moment()
    return Exporter(workspace, context: DatabaseContext(moment, firstWeekday: 1, locale: locale, formulas: formulas), words: .test)
  }

  func export(
    _ scope: ExportScope, as format: ExportFormat = .markdown, _ change: (inout ExportOptions) -> Void = { _ in }, formulas: FormulaCompiler? = nil, source: AttachmentSource? = nil
  ) async throws -> ExportedFiles {
    var options = ExportOptions()
    change(&options)
    let folder = try ArchiveFolder()
    let result = try await exporter(formulas).export(scope, as: format, options: options, to: folder.url, fetching: source)
    #expect(folder.names == [result.url.lastPathComponent])
    return try ExportedFiles(result)
  }

  func printed(_ scope: ExportScope, _ change: (inout ExportOptions) -> Void = { _ in }) async throws -> PrintDocument {
    var options = ExportOptions()
    change(&options)
    return try await exporter().printDocument(scope, options: options)
  }

  func tag(_ page: PageID, _ names: [String]) async throws {
    for name in names {
      let known = try await workspace.read { try $0.tags().first { $0.name == name } }
      advance(by: 1)
      try await workspace.write { moment, transaction in
        let tag = known ?? TagRecord(id: moment.newID(), name: name, color: .blue)
        if known == nil { try tag.create(in: &transaction) }
        try PageTagRecord(page: page, tag: tag.id, addedAt: moment.millis).put(in: &transaction)
      }
    }
  }

  func change(_ page: PageID, _ edit: @Sendable @escaping (inout PageRecord) -> Void) async throws {
    try await workspace.write { _, transaction in try PageRecord.edit(page, in: &transaction, edit) }
  }

  /// Gives a page these blocks in place of its own.
  func write(_ branches: [BlockBranch], on page: PageID) async throws {
    try await edit(page) { tree in
      for root in tree.roots { tree.remove(root) }
      tree.insert(branches, at: BlockPosition(parent: nil, index: 0))
    }
  }
}

extension Block {
  static func text(_ type: BlockType, _ text: String, _ style: InlineStyle = .plain) -> Block { Block(type, RichText(text, style)) }

  static func with(_ type: BlockType, _ text: RichText = .empty, _ change: (inout BlockAttributes) -> Void) -> Block {
    var attributes = BlockAttributes()
    change(&attributes)
    return Block(type, text, attributes: attributes)
  }
}

/// A workspace as someone who uses all of it has it: pages in pages and folders, databases with views, rows with texts, links in every direction, files in every place.
struct RichWorkspace {
  let desk: TestDesk
  let home: PageID
  let guide: PageID
  let folder: PageID
  let inFolder: PageID
  let tasks: TaskDatabase
  let people: PageID
  let ada: PageID
  let write: PageID
  let plain: PageID
  let relation: PropertyID
  let files: PropertyID
  let heading: BlockID
  let picture: FileReference
  let report: FileReference
  let icon: BlobID
  let board: ViewID

  static func make() async throws -> RichWorkspace {
    let desk = try TestDesk()
    let workspace = desk.workspace
    let picture = try await workspace.addFile(Data("a picture".utf8), name: "Sea & Sky.png", type: "public.png", size: (width: 4, height: 3))
    let report = try await workspace.addFile(Data("a report".utf8), name: "Report.pdf", type: "com.adobe.pdf")
    let icon = try await workspace.addFile(Data([0x89, 0x50, 0x4E, 0x47, 1, 2]), name: "", type: "public.png").blob

    let home = try await desk.addPage("Home")
    let guide = try await desk.addPage("Guide: Start / Here", in: .page(home))
    let folder = try await desk.addPage("Archive", in: .workspace, variant: .folder)
    let inFolder = try await desk.addPage("Old Notes", [BlockBranch(.text(.paragraph, "Kept."))], in: .page(folder))
    let tasks = try await TaskDatabase.make(in: desk)
    try await desk.change(tasks.id) { $0.place = PagePlace(.page(home), rank: .first) }
    let people = try await desk.newDatabase("People")
    let ada = try await desk.databases.addRow(to: people, title: "Ada")
    var config = PropertyConfig()
    config.relatedDatabase = people
    let relation = try await desk.databases.addProperty(PropertyDraft("People", .relation, config: config), to: tasks.id)
    let files = try await desk.databases.addProperty(PropertyDraft("Files", .files), to: tasks.id)
    let write = try await tasks.add(
      "Write, \"quoted\"",
      [
        tasks.notes: .text(RichText([InlineSpan("Two "), InlineSpan("bold", InlineStyle(marks: .bold)), InlineSpan("\nlines")])),
        tasks.points: .number(Decimal(string: "2.5") ?? 0),
        tasks.priority: .option(tasks.priorities[2]), tasks.labels: .options([tasks.labelOptions[1], tasks.labelOptions[0]]), tasks.status: .option(tasks.statuses[1]),
        tasks.due: .day(DatabaseDay.today), tasks.isUrgent: .checkbox(true), relation: .relation([ada]), files: .files([report]),
      ])
    let plain = try await tasks.add("Read", [tasks.points: .number(1)])
    try await desk.write([BlockBranch(.text(.paragraph, "The row's text."))], on: write)
    let board = try await desk.addView("By Status", of: tasks.id, .board) { $0.grouping = GroupingRule(.property(tasks.status)) }

    let heading = Block.text(.heading2, "First Steps!")
    try await desk.write(
      [
        BlockBranch(heading), BlockBranch(.text(.paragraph, "Read this.")),
        BlockBranch(Block(.paragraph, RichText([InlineSpan("Back to "), InlineSpan("Home", InlineStyle(target: .page(home)))]))),
      ], on: guide)
    try await desk.write(
      [
        BlockBranch(
          Block(
            .paragraph,
            RichText([
              InlineSpan("See "), InlineSpan("the guide", InlineStyle(target: .page(guide))), InlineSpan(" and "),
              InlineSpan("its start", InlineStyle(target: .block(guide, heading.id))),
              InlineSpan(" by "), InlineSpan("today", InlineStyle(target: .date(DateValue(DatabaseDay.today)))), InlineSpan(", "), InlineSpan("red", InlineStyle(color: .red)),
            ]))),
        BlockBranch(
          .with(.image) { attributes in
            attributes.file = picture
            attributes.widthPermille = 500
            attributes.caption = RichText("The sea")
          }),
        BlockBranch(.with(.file) { $0.file = report }), BlockBranch(.text(.numbered, "One"), [BlockBranch(.text(.numbered, "Inner"))]), BlockBranch(.text(.numbered, "Two")),
        BlockBranch(Block(.todo, RichText("Done"), isChecked: true)),
        BlockBranch(.with(.callout, RichText("Careful")) { $0.icon = .image(icon) }, [BlockBranch(.text(.paragraph, "Inside"))]),
        BlockBranch(
          .with(.databaseView) { attributes in
            attributes.page = tasks.id
            attributes.view = board
          }),
        BlockBranch(
          .with(.columns) { _ in },
          [
            BlockBranch(.with(.column) { $0.columnPermille = 300 }, [BlockBranch(.text(.paragraph, "Left"))]),
            BlockBranch(.with(.column) { $0.columnPermille = 700 }, [BlockBranch(.text(.paragraph, "Right"))]),
          ]),
      ], on: home)
    try await desk.tag(home, ["work", "two words"])
    try await desk.tag(write, ["work"])
    try await desk.change(home) { record in
      record.icon = .emoji("🏠")
      record.cover = .image(picture, offset: 250)
      record.summary = "Where it: all starts"
    }
    try await desk.change(guide) { $0.icon = .image(icon) }
    return RichWorkspace(
      desk: desk, home: home, guide: guide, folder: folder, inFolder: inFolder, tasks: tasks, people: people, ada: ada, write: write, plain: plain, relation: relation,
      files: files,
      heading: heading.id, picture: picture, report: report, icon: icon, board: board)
  }
}

extension TestDesk {
  func addView(_ name: String, of database: PageID, _ layout: ViewLayout, _ change: @Sendable @escaping (inout ViewRecord) -> Void = { _ in }) async throws -> ViewID {
    try await workspace.write { moment, transaction in
      var view = ViewRecord(id: moment.newID(), database: database, name: name, layout: layout, rank: .first)
      change(&view)
      try view.create(in: &transaction)
      return view.id
    }
  }
}
