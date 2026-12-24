import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import Testing

@testable import FolioCore

/// The way to one value inside a stored field, the field first; an array's elements are named by their numbers.
struct JSONPath: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
  let steps: [String]

  init(_ steps: [String]) { self.steps = steps }
  init(stringLiteral value: String) { self.init(value.split(separator: ".").map(String.init)) }

  var description: String { steps.joined(separator: ".") }
  func appending(_ step: String) -> JSONPath { JSONPath(steps + [step]) }
}

extension JSONValue {
  func value(at steps: some Collection<String>) -> JSONValue? {
    guard let step = steps.first else { return self }
    let next = Int(step).flatMap { index in arrayValue.flatMap { $0.indices.contains(index) ? $0[index] : nil } } ?? objectValue?[step]
    return next?.value(at: steps.dropFirst())
  }

  /// With one value set, or taken out for nil. An array takes a new element at its end.
  func setting(_ steps: some Collection<String>, to value: JSONValue?) -> JSONValue? {
    guard let step = steps.first else { return value }
    if var elements = arrayValue, let index = Int(step) {
      if index == elements.count { elements.append(.null) }
      guard elements.indices.contains(index), let changed = elements[index].setting(steps.dropFirst(), to: value) else { return nil }
      elements[index] = changed
      return .array(elements)
    }
    var members = objectValue ?? [:]
    if let changed = (members[step] ?? .object([:])).setting(steps.dropFirst(), to: value) { members[step] = changed } else { members[step] = nil }
    return .object(members)
  }

  /// The way to every object in it.
  func objects(under path: JSONPath) -> [JSONPath] {
    switch self {
    case .object(let members): [path] + members.sorted { $0.key < $1.key }.flatMap { $0.value.objects(under: path.appending($0.key)) }
    case .array(let elements): elements.enumerated().flatMap { $0.element.objects(under: path.appending("\($0.offset)")) }
    case .null, .bool, .int, .string: []
    }
  }
}

/// A record with every member set, what a newer build could say in it, and edits an owner makes meanwhile.
struct NewerRecord: Sendable, CustomTestStringConvertible {
  /// Something in place of a value this build knows.
  struct Unknown: Sendable {
    let path: JSONPath
    let value: JSONValue
    /// Whether the record that was read says that something is there; nil for what only looks different.
    let isTold: (@Sendable (EntityRef, [String: JSONValue]) throws -> Bool)?
  }

  struct Edit: Sendable {
    let path: JSONPath
    let value: JSONValue?
    /// Whether what it changes was there to be changed.
    let apply: @Sendable (EntityRef, inout WriteTransaction) throws -> Bool
  }

  let testDescription: String
  let kind: FolioKind
  /// Every member a record of the kind can have.
  let names: Set<String>
  let make: @Sendable (UUID) -> (ref: EntityRef, fields: [String: JSONValue])
  /// What this build writes after reading.
  let read: @Sendable (EntityRef, [String: JSONValue]) throws -> [String: JSONValue]
  fileprivate(set) var unknowns = [Unknown]()
  fileprivate(set) var edits = [Edit]()
}

private struct NewerSample<Record: FolioRecord> {
  private(set) var record: NewerRecord

  init(_ name: String? = nil, _ make: @escaping @Sendable (UUID) -> Record) {
    record = NewerRecord(
      testDescription: name.map { "\(Record.kind.rawValue) \($0)" } ?? Record.kind.rawValue, kind: Record.kind, names: Set(Record.Field.allCases.map(\.rawValue)),
      make: { id in
        let record = make(id)
        return (record.ref, Self.fields(of: record))
      },
      read: { ref, fields in Self.fields(of: try Self.read(ref, fields)) })
  }

  mutating func unknown(_ path: JSONPath, _ value: JSONValue = "hologram", told isTold: (@Sendable (Record) -> Bool)? = nil) {
    guard let isTold else { return record.unknowns.append(NewerRecord.Unknown(path: path, value: value, isTold: nil)) }
    record.unknowns.append(NewerRecord.Unknown(path: path, value: value) { ref, fields in isTold(try Self.read(ref, fields)) })
  }

  /// For what is there whatever a newer build wrote.
  mutating func edit(_ path: JSONPath, _ value: JSONValue?, _ change: @escaping @Sendable (inout Record) -> Void) {
    edit(
      path, value,
      whereThere: { record in
        change(&record)
        return true
      })
  }

  mutating func edit(_ path: JSONPath, _ value: JSONValue?, whereThere change: @escaping @Sendable (inout Record) -> Bool) {
    record.edits.append(
      NewerRecord.Edit(path: path, value: value) { ref, transaction in
        var isThere = false
        try Record.edit(ref, in: &transaction) { record in isThere = change(&record) }
        return isThere
      })
  }

  private static func fields(of record: Record) -> [String: JSONValue] { record.members.values.merging(record.identityMembers) { $1 } }

  private static func read(_ ref: EntityRef, _ fields: [String: JSONValue]) throws -> Record {
    try Record(ref: ref, reading: FolioMemberReader(Dictionary(uniqueKeysWithValues: fields.map { (ExactString($0.key), $0.value) })))
  }
}

extension NewerRecord {
  private static let blob = BlobID.random()
  private static let later = CivilDate(year: 2026, month: 4, day: 1) ?? CivilDate(dayNumber: 0)
  private static let other = FolioID<PageScope>.new()
  private static let field = PropertyID.new()
  private static let styled = InlineStyle(marks: [.bold, .code], color: .red, highlight: .yellow, target: .url("https://example.com"))
  private static let words = RichText([InlineSpan("Read ", styled), InlineSpan("this page", InlineStyle(target: .page(other)))])
  private static let file = FileReference(blob: blob, name: "Plan.pdf", type: "com.adobe.pdf", bytes: 6, width: 4, height: 3)
  private static let unknownObject: JSONValue = ["hologram": ["depth": 3]]

  static let all: [NewerRecord] = [
    page(), coveredPage(), block(), tag(), pageTag(), property(), rollup(), option(), view(), database(), template(), version(), conflict(), settings(), textCell(), filesCell(),
    dateCell(), optionsCell(),
  ]

  private static func page() -> NewerRecord {
    var sample = NewerSample<PageRecord> { id in
      var page = PageRecord(
        id: PageID(id), createdAt: 5, title: "Plan", icon: .symbol("star", .blue), cover: .color(.green), place: PagePlace(.page(other), rank: .first), summary: "About",
        editedAt: 9)
      (page.favorite, page.isLocked, page.trashedAt) = (.first, true, 7)
      (page.layout.font, page.layout.isFullWidth) = (.serif, true)
      return page
    }
    sample.unknown("variant") { $0.variant.known == nil }
    sample.unknown("icon", unknownObject) { $0.hasUnknownIcon && $0.icon == nil }
    sample.unknown("icon.color")
    sample.unknown("cover", unknownObject) { $0.hasUnknownCover && $0.cover == nil }
    sample.unknown("cover.color") { $0.hasUnknownCover }
    sample.unknown("place.in")
    sample.unknown("layout.font")
    sample.edit("title", "Other") { $0.title = "Other" }
    sample.edit("icon", ["emoji": "x"]) { $0.icon = .emoji("x") }
    sample.edit("cover", ["color": "red"]) { $0.cover = .color(.red) }
    sample.edit("place.rank", "a5") { $0.place.rank = rank("a5") }
    sample.edit("layout.small_text", true) { $0.layout.usesSmallText = true }
    sample.edit("layout.font", "mono") { $0.layout.font = .mono }
    sample.edit("trashed", nil) { $0.trashedAt = nil }
    sample.edit("favorite", nil) { $0.favorite = nil }
    sample.edit("summary", nil) { $0.summary = "" }
    return sample.record
  }

  private static func coveredPage() -> NewerRecord {
    var sample = NewerSample<PageRecord>("with a picture") { id in
      PageRecord(id: PageID(id), createdAt: 5, icon: .image(blob), cover: .image(file, offset: 200), place: PagePlace(.workspace, rank: .first))
    }
    sample.unknown("cover.file", unknownObject) { $0.hasUnknownCover }
    sample.edit("title", "Other") { $0.title = "Other" }
    return sample.record
  }

  private static func block() -> NewerRecord {
    var sample = NewerSample<BlockRecord> { id in
      var attributes = BlockAttributes()
      (attributes.color, attributes.icon, attributes.file, attributes.caption) = (.blue, .symbol("star", .red), file, words)
      attributes.tableColumns = [TableColumn(id: "a", width: 90), TableColumn(id: "b")]
      attributes.cells = ["a": words, "b": "plain"]
      attributes.condition = TemplateCondition(key: "who", .equals, "me")
      var record = BlockRecord(
        id: BlockID(id), place: BlockPlace(page: other, parent: .new(), rank: .first), type: .known(.callout), text: BlockText(words, version: TextVersion(["one": 2])),
        attributes: attributes, isChecked: true)
      record.attributeVersions[.caption] = TextVersion(["one": 1])
      record.attributeVersions[.cell(column: "a")] = TextVersion(["two": 1])
      return record
    }
    sample.unknown("type") { $0.type.known == nil }
    sample.unknown("text.text.0.m", "bcZ")
    sample.unknown("text.text.0.m", "bz")
    sample.unknown("text.text.0.c")
    sample.unknown("text.text.0.h")
    sample.unknown("text.text.1.p", unknownObject)
    sample.unknown("attributes.color")
    sample.unknown("attributes.icon", unknownObject)
    sample.unknown("attributes.condition.is") { $0.attributes.holdsUnknownCondition }
    sample.unknown("attributes.condition", unknownObject) { $0.attributes.holdsUnknownCondition }
    sample.unknown("attributes.cells.b", unknownObject)
    sample.unknown("attributes.caption.0.c")
    sample.edit("text.text.2", "!") { $0.text?.text.append("!") }
    sample.edit("text.version.one", 3) { record in record.text = record.text.map { changed($0) } }
    sample.edit("place.rank", "a5") { $0.place.rank = rank("a5") }
    sample.edit("checked", nil) { $0.isChecked = false }
    sample.edit("type", "quote") { $0.type = .known(.quote) }
    sample.edit("attributes.color", "red") { $0.attributes.color = .red }
    sample.edit("attributes.caption.2", "!") { $0.attributes.caption.append("!") }
    sample.edit("attributes.cells.c", ["new"]) { $0.attributes.cells["c"] = "new" }
    sample.edit("attributes.columns.1.width", 70) { $0.attributes.tableColumns[1].width = 70 }
    sample.edit("attributes.file.name", "Other") { $0.attributes.file?.name = "Other" }
    sample.edit(
      "attributes.condition.value", "you",
      whereThere: { record in
        guard record.attributes.condition != nil else { return false }
        record.attributes.condition?.value = "you"
        return true
      })
    sample.edit("attributes.versions.cells.b", ["two": 1]) { $0.attributeVersions[.cell(column: "b")] = TextVersion(["two": 1]) }
    return sample.record
  }

  private static func changed(_ text: BlockText) -> BlockText {
    var text = text
    text.version = text.version.advanced(by: "one")
    return text
  }

  private static func tag() -> NewerRecord {
    var sample = NewerSample<TagRecord> { TagRecord(id: TagID($0), name: "work", color: .blue) }
    sample.unknown("color")
    sample.edit("name", "Work") { $0.name = "Work" }
    sample.edit("color", "red") { $0.color = .red }
    return sample.record
  }

  private static func pageTag() -> NewerRecord {
    var sample = NewerSample<PageTagRecord> { PageTagRecord(page: PageID($0), tag: .new(), addedAt: 4) }
    sample.edit("added_at", 5) { $0.addedAt = 5 }
    return sample.record
  }

  private static func property() -> NewerRecord {
    var sample = NewerSample<PropertyRecord> { id in
      var config = PropertyConfig()
      (config.numberStyle, config.decimals, config.currency) = (.currency, 2, "USD")
      return PropertyRecord(id: PropertyID(id), database: other, name: "Price", type: .number, config: config, rank: .first)
    }
    sample.unknown("type") { $0.type.known == nil }
    sample.unknown("config.number_style")
    sample.edit("name", "Cost") { $0.name = "Cost" }
    sample.edit("config.decimals", 3) { $0.config.decimals = 3 }
    sample.edit("config.number_style", "percent") { $0.config.numberStyle = .percent }
    sample.edit("rank", "a5") { $0.rank = rank("a5") }
    return sample.record
  }

  private static func rollup() -> NewerRecord {
    var sample = NewerSample<PropertyRecord>("rollup") { id in
      var config = PropertyConfig()
      (config.rollupRelation, config.rollupField, config.rollupFunction) = (field, .property(field), .sum)
      return PropertyRecord(id: PropertyID(id), database: other, name: "Total", type: .rollup, config: config, rank: .first)
    }
    sample.unknown("config.rollup_field") { $0.config.holdsUnknownRollup }
    sample.unknown("config.rollup_function") { $0.config.holdsUnknownRollup }
    sample.edit("name", "Sum") { $0.name = "Sum" }
    sample.edit("config.rollup_function", "average") { $0.config.rollupFunction = .average }
    sample.edit("config.rollup_field", "title") { $0.config.rollupField = .title }
    return sample.record
  }

  private static func option() -> NewerRecord {
    var sample = NewerSample<OptionRecord> { OptionRecord(id: OptionID($0), property: field, name: "Doing", color: .blue, group: .active, rank: .first) }
    sample.unknown("color") { $0.color == .gray }
    sample.unknown("group") { $0.group == nil }
    sample.edit("name", "Now") { $0.name = "Now" }
    sample.edit("color", "red") { $0.color = .red }
    sample.edit("group", "done") { $0.group = .done }
    return sample.record
  }

  private static func view() -> NewerRecord {
    var sample = NewerSample<ViewRecord> { id in
      var options = ViewOptions()
      (options.cardSize, options.preview, options.timelineScale, options.wrapsCells) = (.small, .content, .week, true)
      (options.dateField, options.endField, options.calculations) = (.created, .property(field), [.title: .countAll, .property(field): .sum])
      let filter = FilterNode.all([
        .condition(FilterCondition(.property(field), .greater, .number(3))),
        .any([.condition(FilterCondition(.created, .within, .span(.thisWeek))), .condition(FilterCondition(.edited, .before, .relativeDay(.today)))]),
      ])
      return ViewRecord(
        id: ViewID(id), database: other, name: "Board", layout: .board, filter: filter, sorts: [SortRule(.title, ascending: false), SortRule(.created)],
        grouping: GroupingRule(.created, granularity: .week, hidesEmpty: true, hidden: ["2026-03-09"]),
        columns: [ViewColumn(.title, width: 200), ViewColumn(.property(field), visible: false)], options: options, rank: .first)
    }
    sample.unknown("layout") { $0.layout.known == nil }
    sample.unknown("filter", unknownObject) { $0.unknownParts == [.filter] }
    sample.unknown("filter.all.0.is") { $0.unknownParts == [.filter] && $0.filter?.conditions.count == 2 }
    sample.unknown("filter.all.0.field") { $0.unknownParts == [.filter] }
    sample.unknown("filter.all.0.value", unknownObject) { $0.unknownParts == [.filter] }
    sample.unknown("filter.all.0.value.number", "about 3") { $0.unknownParts == [.filter] }
    sample.unknown("filter.all.1", ["none": []]) { $0.unknownParts == [.filter] && $0.filter?.conditions.count == 1 }
    sample.unknown("filter.all.1.any.0.value.span") { $0.unknownParts == [.filter] }
    sample.unknown("filter.all.1.any.1.value.relative") { $0.unknownParts == [.filter] }
    sample.unknown("sorts.0.field") { $0.unknownParts == [.sorts] }
    sample.unknown("sorts.0.field", unknownObject) { $0.unknownParts == [.sorts] }
    sample.unknown("grouping.field") { $0.unknownParts == [.grouping] }
    sample.unknown("grouping.by") { $0.unknownParts == [.grouping] }
    sample.unknown("columns.0.field") { $0.unknownParts == [.columns] }
    sample.unknown("options.date") { $0.unknownParts == [.dates] }
    sample.unknown("options.end", unknownObject) { $0.unknownParts == [.dates] }
    sample.unknown("options.calculations.title") { $0.unknownParts == [.calculations] }
    sample.unknown("options.calculations.hologram", "sum") { $0.unknownParts == [.calculations] }
    sample.unknown("options.card_size") { $0.unknownParts == [.appearance] }
    sample.unknown("options.preview") { $0.unknownParts == [.appearance] }
    sample.unknown("options.scale") { $0.unknownParts == [.appearance] }
    sample.unknown("options.icon", unknownObject) { $0.unknownParts == [.appearance] }
    sample.edit("name", "Other") { $0.name = "Other" }
    sample.edit("layout", "list") { $0.layout = .known(.list) }
    sample.edit(
      "filter.all.0.value", ["number": "4"],
      whereThere: { view in
        guard case .all(var nodes)? = view.filter, case .condition(var condition)? = nodes.first else { return false }
        condition.operand = .number(4)
        nodes[0] = .condition(condition)
        view.filter = .all(nodes)
        return true
      })
    sample.edit(
      "filter.all.1.any.0.is", "equals",
      whereThere: { view in
        guard case .all(var nodes)? = view.filter, case .any(var inner)? = nodes.last, case .condition(var condition)? = inner.first else { return false }
        condition.comparison = .equals
        inner[0] = .condition(condition)
        nodes[1] = .any(inner)
        view.filter = .all(nodes)
        return true
      })
    sample.edit("sorts.0.descending", nil) { $0.sorts[0].isAscending = true }
    sample.edit("sorts.1.field", "edited") { $0.sorts[1].field = .edited }
    sample.edit("grouping.hidden.1", "none") { $0.grouping?.hidden.append("none") }
    sample.edit("grouping.by", "year") { $0.grouping?.granularity = .year }
    sample.edit("grouping", nil) { $0.grouping = nil }
    sample.edit("columns.0.width", 300) { $0.columns[0].width = 300 }
    sample.edit("columns.1.hidden", nil) { $0.columns[1].isVisible = true }
    sample.edit("options.card_size", "large") { $0.options.cardSize = .large }
    sample.edit("options.calculations.created", "earliest") { $0.options.calculations[.created] = .earliest }
    sample.edit("options.calculations.title", "count_empty") { $0.options.calculations[.title] = .countEmpty }
    return sample.record
  }

  private static func database() -> NewerRecord {
    var sample = NewerSample<ViewRecord>("with one condition") {
      ViewRecord(id: ViewID($0), database: other, name: "", layout: .table, filter: .condition(FilterCondition(.title, .isNotEmpty)), rank: .first)
    }
    sample.unknown("filter.is") { $0.unknownParts == [.filter] && $0.filter?.conditions.isEmpty == true }
    sample.edit("name", "Other") { $0.name = "Other" }
    return sample.record
  }

  private static func template() -> NewerRecord {
    var sample = NewerSample<TemplateRecord> { id in
      TemplateRecord(
        id: TemplateID(id), variant: .page, root: other, database: other, name: "Weekly", icon: .symbol("star", .blue), summary: "About",
        form: [FormField(key: "who", label: "Who?", type: .choice, help: "One", required: true, choices: ["me", "you"], defaultText: "me"), FormField(key: "why", label: "Why?")],
        recurrence: RecurrenceRule(.weekly, every: 2, weekdays: [1, 3], start: DatabaseDay.today, end: later), destination: other, rank: .first)
    }
    sample.unknown("variant") { $0.variant.known == nil }
    sample.unknown("icon", unknownObject) { $0.hasUnknownIcon }
    sample.unknown("form.0.type") { $0.form[0].unknownType == "hologram" && $0.form[0].type == .text && $0.form[0].choices.count == 2 }
    sample.unknown("recurrence.frequency") { $0.recurrence?.unknownFrequency == "hologram" }
    sample.edit("name", "Daily") { $0.name = "Daily" }
    sample.edit("icon", ["emoji": "x"]) { $0.icon = .emoji("x") }
    sample.edit("form.0.label", "Who now?") { $0.form[0].label = "Who now?" }
    sample.edit("form.0.type", "number") { $0.form[0].type = .number }
    sample.edit("form.1.help", "Say") { $0.form[1].help = "Say" }
    sample.edit("recurrence.paused", true) { $0.recurrence?.isPaused = true }
    sample.edit("recurrence.interval", 3) { $0.recurrence?.interval = 3 }
    sample.edit("recurrence.frequency", "yearly") { $0.recurrence?.frequency = .yearly }
    sample.edit("recurrence.end", nil) { $0.recurrence?.end = nil }
    return sample.record
  }

  private static func version() -> NewerRecord {
    var sample = NewerSample<VersionRecord> { id in
      VersionRecord(
        id: VersionID(id), page: other, createdAt: 5, reason: .named, name: "Draft", title: "Plan", digest: "d", blockCount: 2, attachments: [blob],
        body: .inline(["format": 1, "blocks": [["id": "x", "type": "paragraph"]]]))
    }
    sample.unknown("reason") { $0.reason.known == nil }
    sample.unknown("body.blocks.0.type")
    sample.edit("name", nil) { $0.name = nil }
    return sample.record
  }

  private static func conflict() -> NewerRecord {
    var sample = NewerSample<ConflictRecord> { ConflictRecord(id: ConflictID($0), page: other, block: .new(), place: .cell(column: "a"), text: words, keptAt: 4) }
    sample.unknown("place", unknownObject) { $0.place == .unknown(unknownObject) }
    sample.unknown("place") { $0.place == .unknown("hologram") }
    sample.unknown("text.0.c")
    return sample.record
  }

  private static func settings() -> NewerRecord {
    var sample = NewerSample<SettingsRecord> { _ in
      SettingsRecord(name: "Home", icon: .symbol("star", .blue), weekStart: 1, trashDays: 7, starterAdded: true, quickNoteTemplate: .new())
    }
    sample.unknown("icon", unknownObject) { $0.hasUnknownIcon }
    sample.edit("name", "Work") { $0.name = "Work" }
    sample.edit(
      "icon", nil,
      whereThere: { settings in
        defer { settings.icon = nil }
        return settings.icon != nil
      })
    return sample.record
  }

  private static func textCell() -> NewerRecord {
    var sample = cell("text", .text(words))
    sample.unknown("value.text.0.c")
    sample.unknown("value", unknownObject) { $0.value == .unknown(unknownObject) }
    return sample.record
  }

  private static func filesCell() -> NewerRecord {
    var sample = cell("files", .files([file]))
    sample.unknown("value.files.0.blob", told: isUnknown)
    return sample.record
  }

  private static func dateCell() -> NewerRecord {
    var sample = cell("date", .date(DateValue(DatabaseDay.today, minute: 60, end: later)))
    sample.unknown("value.date", "2026-W10") { $0.value == .unknown(["date": "2026-W10"]) }
    return sample.record
  }

  private static func optionsCell() -> NewerRecord {
    var sample = cell("options", .options([.new(), .new()]))
    sample.unknown("value.options.0", told: isUnknown)
    return sample.record
  }

  private static func cell(_ name: String, _ value: CellValue) -> NewerSample<CellRecord> {
    var sample = NewerSample<CellRecord>("of \(name)") { CellRecord(row: PageID($0), property: field, value: value) }
    sample.edit("value", ["checkbox": true]) { $0.value = .checkbox(true) }
    return sample
  }

  @Sendable private static func isUnknown(_ cell: CellRecord) -> Bool {
    guard case .unknown = cell.value else { return false }
    return true
  }

  private static func rank(_ text: String) -> Rank { Rank(text) ?? .first }
}
