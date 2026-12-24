import Foundation
import ShadowCore
import Testing

@testable import FolioCore

/// The workspace the export is tested with, and in it whatever it lacks: each kind of block, each kind of property, both sides of a relation, views of all layouts.
struct WholeWorkspace {
  let rich: RichWorkspace
  /// A page with every kind of block.
  let blocks: PageID
  /// The page every link in it leads to, and a heading there.
  let target: PageID
  let heading: BlockID

  var desk: TestDesk { rich.desk }
  var tasks: TaskDatabase { rich.tasks }

  static func make() async throws -> WholeWorkspace {
    let rich = try await RichWorkspace.make()
    let desk = rich.desk
    try await addProperties(to: rich)
    try await addViews(to: rich)

    let inner = try await desk.addPage("Inner folder", in: .page(rich.folder), variant: .folder)
    try await desk.addPage("Empty folder", in: .page(inner), variant: .folder)
    let target = try await desk.addPage("Target", in: .page(inner))
    let heading = Block.text(.heading3, "Same")
    try await desk.write([BlockBranch(.text(.heading3, "Same")), BlockBranch(heading), BlockBranch(.text(.paragraph, "At the end"))], on: target)
    try await desk.addPage("Under a row", [BlockBranch(.text(.paragraph, "Deep down"))], in: .page(rich.write))
    let untitled = try await desk.addPage("", [BlockBranch(.text(.paragraph, "Without a title"))])
    let blocks = try await desk.addPage("Every block")
    try await desk.write(everyBlock(rich, untitled, target, heading.id), on: blocks)
    try await desk.change(blocks) { record in
      record.isLocked = true
      record.layout.isFullWidth = true
      record.icon = .symbol("star", .red)
      record.cover = .color(.purple)
    }
    _ = try await desk.templates.create(.page, named: "Entry", for: rich.tasks.id)
    return WholeWorkspace(rich: rich, blocks: blocks, target: target, heading: heading.id)
  }

  func page(_ title: String) async throws -> PageID {
    let pages = try await desk.workspace.read { reads in try reads.all(PageRecord.self) }
    return try #require(pages.first { $0.title == title }, "there is no page \(title)").id
  }

  /// A property of the tasks.
  func property(_ name: String) async throws -> PropertyID {
    let properties = try await desk.workspace.read { [tasks] reads in try reads.properties(of: tasks.id) }
    return try #require(properties.first { $0.name == name }, "there is no property \(name)").id
  }

  private static func addProperties(to rich: RichWorkspace) async throws {
    let (desk, tasks) = (rich.desk, rich.tasks)
    let writes = desk.databases
    let (blockedBy, blocks) = try await writes.addTwoWayRelation("Blocked By", in: tasks.id, to: tasks.id, otherName: "Blocks")
    let (owners, owned) = try await writes.addTwoWayRelation("Owners", in: tasks.id, to: rich.people, otherName: "Owns")
    var formula = PropertyDraft("Double", .formula)
    formula.config.formula = "{\(tasks.points.text)} * 2"
    _ = try await writes.addProperty(formula, to: tasks.id)
    var rollup = PropertyDraft("Points Owned", .rollup)
    rollup.config.rollupRelation = owned
    rollup.config.rollupField = .property(tasks.points)
    rollup.config.rollupFunction = .sum
    let sum = try await writes.addProperty(rollup, to: rich.people)
    var budget = PropertyDraft("Budget", .number)
    budget.config.numberStyle = .currency
    budget.config.currency = "EUR"
    budget.config.decimals = 2
    let money = try await writes.addProperty(budget, to: tasks.id)
    let site = try await writes.addProperty(PropertyDraft("Site", .url), to: tasks.id)
    let mail = try await writes.addProperty(PropertyDraft("Mail", .email), to: tasks.id)
    let phone = try await writes.addProperty(PropertyDraft("Phone", .phone), to: tasks.id)
    _ = try await writes.addProperty(PropertyDraft("Made", .createdTime), to: tasks.id)
    _ = try await writes.addProperty(PropertyDraft("Changed", .editedTime), to: tasks.id)
    var span = PropertyDraft("Span", .date)
    span.config.includesTime = true
    let when = try await writes.addProperty(span, to: tasks.id)
    let grace = try await writes.addRow(to: rich.people, title: "Grace, \"Amazing\" Hopper")
    let day = DatabaseDay.today
    _ = try await tasks.add(
      "Plan",
      [
        blockedBy: .relation([rich.write, rich.plain]), owners: .relation([grace, rich.ada]), money: .number(Decimal(string: "1234.50") ?? 0),
        site: .words("https://example.com/a?b=c,d"),
        mail: .words("ada@example.com"), phone: .words("+49 30 1234"), tasks.points: .number(-3), tasks.isUrgent: .checkbox(false),
        when: .date(DateValue(day, minute: 9 * 60, end: CivilDate(dayNumber: day.dayNumber + 2), endMinute: 17 * 60 + 30)),
        tasks.notes: .text(
          RichText([
            InlineSpan("Ask "), InlineSpan("Ada", InlineStyle(target: .page(rich.ada))), InlineSpan(" by "), InlineSpan("then", InlineStyle(target: .date(DateValue(day)))),
            InlineSpan("; see "), InlineSpan("this", InlineStyle(target: .url("https://example.com"))),
          ])),
      ])
    _ = (blocks, sum)
  }

  private static func addViews(to rich: RichWorkspace) async throws {
    let (desk, tasks) = (rich.desk, rich.tasks)
    let open = FilterNode.all([
      .condition(FilterCondition(.property(tasks.status), .notEquals, .options([tasks.statuses[2]]))),
      .any([.condition(FilterCondition(.property(tasks.points), .greater, .number(0))), .condition(FilterCondition(.title, .contains, .text("Plan")))]),
    ])
    _ = try await desk.addView("Table", of: tasks.id, .table) { view in
      view.filter = open
      view.sorts = [SortRule(.property(tasks.points), ascending: false), SortRule(.title)]
      view.columns = [ViewColumn(.title, width: 300), ViewColumn(.property(tasks.points)), ViewColumn(.property(tasks.notes), visible: false), ViewColumn(.created)]
      view.options.calculations = [.property(tasks.points): .sum]
    }
    for layout in [ViewLayout.list, .gallery, .calendar, .timeline] {
      _ = try await desk.addView("As \(layout.rawValue)", of: tasks.id, layout) { view in
        view.options.dateField = .property(tasks.due)
        view.options.timelineScale = .quarter
        view.options.cardSize = .large
        view.grouping = GroupingRule(.property(tasks.priority), hidesEmpty: true, hidden: [tasks.priorities[0].text])
      }
    }
  }

  private static func everyBlock(_ rich: RichWorkspace, _ untitled: PageID, _ target: PageID, _ heading: BlockID) -> [BlockBranch] {
    let mixed = RichText([
      InlineSpan("Plain, "), InlineSpan("bold", InlineStyle(marks: .bold)), InlineSpan(", "), InlineSpan("both", InlineStyle(marks: [.bold, .italic])), InlineSpan(", "),
      InlineSpan("under", InlineStyle(marks: .underline)), InlineSpan(", "), InlineSpan("struck", InlineStyle(marks: .strikethrough)), InlineSpan(", "),
      InlineSpan("code *x*", InlineStyle(marks: .code)), InlineSpan(", "), InlineSpan("green", InlineStyle(color: .green)), InlineSpan(", "),
      InlineSpan("lit", InlineStyle(highlight: .yellow)), InlineSpan(", "), InlineSpan("lit red", InlineStyle(highlight: .red)), InlineSpan(", "),
      InlineSpan("web", InlineStyle(target: .url("https://example.com/a_(b)?c=1&d=2"))), InlineSpan(", "), InlineSpan("", InlineStyle(target: .page(untitled))), InlineSpan(", "),
      InlineSpan("Same", InlineStyle(target: .block(target, heading))), InlineSpan(", "),
      InlineSpan("today", InlineStyle(target: .date(DateValue(DatabaseDay.today, minute: 570)))), InlineSpan("\n*not* _this_ [x](y) <b> &amp; #tag 1. \\"),
    ])
    func word(_ text: String) -> BlockBranch { BlockBranch(.text(.paragraph, text)) }
    var todo = Block(.todo, RichText("Open"))
    todo.attributes.color = .blue
    let row = { (cells: [String: RichText]) in BlockBranch(.with(.tableRow) { $0.cells = cells }) }
    return [
      BlockBranch(Block(.paragraph, mixed), [word("Indented"), BlockBranch(.with(.paragraph, RichText("Colored")) { $0.color = .red })]),
      BlockBranch(.text(.heading1, "One")), BlockBranch(.text(.heading2, "Two")),
      BlockBranch(.with(.heading3, RichText("Three")) { $0.isToggleable = true }, [word("Folded away")]),
      BlockBranch(.text(.bulleted, "Point"), [BlockBranch(.text(.bulleted, "Deeper"), [BlockBranch(.text(.numbered, "First")), BlockBranch(.text(.numbered, "Second"))])]),
      BlockBranch(todo, [BlockBranch(Block(.todo, RichText("Done"), isChecked: true))]), BlockBranch(.text(.toggle, "Toggle"), [word("Inside"), word("And more")]),
      BlockBranch(.text(.quote, "Quote\nof two lines"), [BlockBranch(.text(.bulleted, "In a quote"))]),
      BlockBranch(.with(.callout, RichText("Mind")) { ($0.icon, $0.color) = (.symbol("bolt", .orange), .orange) }, [word("In a callout")]),
      BlockBranch(.with(.code, RichText("let a = \"```\"\n\n  b")) { ($0.language, $0.wrapsLines, $0.caption) = ("swift", true, RichText("Some code")) }),
      BlockBranch(Block(.divider)), word(""), word("After a blank one"),
      BlockBranch(
        .with(.image) { ($0.file, $0.widthPermille, $0.caption, $0.url) = (rich.picture, 400, RichText("Sea", InlineStyle(marks: .italic)), "https://example.com/sea") }),
      BlockBranch(.with(.file) { ($0.file, $0.caption) = (rich.report, RichText("The report")) }),
      BlockBranch(.with(.bookmark) { ($0.url, $0.linkTitle, $0.linkSummary, $0.caption) = ("https://example.com/", "A site", "About it", RichText("Worth it")) }),
      BlockBranch(
        .with(.table) { table in
          table.tableColumns = [TableColumn(id: "x", width: 120), TableColumn(id: "y")]
          (table.hasHeaderRow, table.hasHeaderColumn, table.caption) = (true, true, RichText("A table"))
        },
        [
          row(["x": RichText("Name"), "y": RichText("Worth | more")]), row(["x": RichText("a", InlineStyle(marks: .bold)), "y": RichText("two\nlines", InlineStyle(color: .red))]),
          row(["y": RichText("Home", InlineStyle(target: .page(rich.home)))]),
        ]),
      BlockBranch(
        Block(.columns),
        [
          BlockBranch(.with(.column) { $0.columnPermille = 250 }, [word("Left"), BlockBranch(.text(.todo, "Left too"))]),
          BlockBranch(.with(.column) { $0.columnPermille = 750 }, [BlockBranch(.text(.heading2, "Right"))]),
        ]),
      BlockBranch(.with(.pageLink) { $0.page = rich.folder }), BlockBranch(.with(.pageLink) { $0.page = target }),
      BlockBranch(.with(.databaseView) { ($0.page, $0.view) = (rich.tasks.id, rich.board) }), BlockBranch(.with(.databaseView) { $0.page = rich.people }),
      BlockBranch(.with(.conditional) { $0.condition = TemplateCondition(key: "kind", .equals, "Client") }, [word("Only for clients")]), BlockBranch(Block(.contents)),
      word("The end"),
    ]
  }
}

/// An export on its way into another workspace, with whatever became of its files in between.
struct Trip {
  enum Way: CaseIterable {
    case archive
    case folder
  }

  static let formulas: FormulaCompiler = FormulaEngine.compile

  let source: TestDesk
  let export: ExportedFiles
  var files: [String: Data]

  init(_ source: TestDesk, _ scope: ExportScope = .workspace, as format: ExportFormat = .markdown, _ change: (inout ExportOptions) -> Void = { _ in }) async throws {
    self.source = source
    export = try await source.export(scope, as: format, change, formulas: Self.formulas)
    files = export.entries
  }

  func text(_ path: String) throws -> String { String(decoding: try #require(files[path], "\(path) is not in \(files.keys.sorted())"), as: UTF8.self) }

  /// Another program's change of a file. What it looks for has to be there.
  mutating func edit(_ path: String, _ words: String, to others: String, _ location: SourceLocation = #_sourceLocation) throws {
    let text = try text(path)
    #expect(text.contains(words), "\(words) is not in \(text)", sourceLocation: location)
    files[path] = Data(text.replacing(words, with: others).utf8)
  }

  mutating func move(_ path: String, to other: String, _ location: SourceLocation = #_sourceLocation) {
    #expect(files[path] != nil, "\(path) is not in \(files.keys.sorted())", sourceLocation: location)
    files[other] = files.removeValue(forKey: path)
  }

  /// A folder with everything in it.
  mutating func moveFolder(_ path: String, to other: String, _ location: SourceLocation = #_sourceLocation) {
    #expect(files.keys.contains { $0.utf8.starts(with: (path + "/").utf8) }, "\(path) is not in \(files.keys.sorted())", sourceLocation: location)
    for (name, data) in files where name.utf8.starts(with: (path + "/").utf8) {
      files[name] = nil
      files[other + String(name.unicodeScalars.dropFirst(path.unicodeScalars.count))] = data
    }
  }

  /// Everything again, in a workspace of its own.
  func bring(_ way: Way = .archive, options: ImportOptions = ImportOptions()) async throws -> (content: ImportedContent, text: WorkspaceText) {
    let desk = try ImportDesk(seed: 9)
    let content = try await desk.bring(try way == .archive ? desk.zip(files, as: "Workspace.zip") : desk.place(onDisk: files, in: "Workspace"), options: options)
    return (content, try await WorkspaceText(desk.desk, content.outcome.roots))
  }
}

extension ImportDesk {
  /// Files of an archive as unpacking it leaves them, with its empty folders.
  func place(onDisk files: [String: Data], in name: String) throws -> URL {
    let root = try place(files.filter { $0.key.unicodeScalars.last != "/" }, in: name)
    for path in files.keys where path.unicodeScalars.last == "/" {
      try FileManager.default.createDirectory(at: root.appending(path: path, directoryHint: .isDirectory), withIntermediateDirectories: true)
    }
    return root
  }
}
