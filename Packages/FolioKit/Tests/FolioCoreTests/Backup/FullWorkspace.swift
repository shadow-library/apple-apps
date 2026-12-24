import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

@testable import FolioCore

/// A workspace with every kind of record, every field of each filled, and every type of block, property, cell and view. `later` says in every object something only a
/// newer version of the app would, and adds records of types only that one knows.
struct FullWorkspace {
  let desk: TestDesk
  let blobs: [BlobID]
  let later: Bool

  /// Text no two programs write alike by accident: composed and not, right to left, outside the basic plane, with a line of its own.
  static let words = "Cafe\u{301} caf\u{E9} \u{5E9}\u{5DC}\u{5D5}\u{5DD} \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} \u{2028}\u{0}\\ \"end\""

  init(_ desk: TestDesk, later: Bool) async throws {
    self.desk = desk
    self.later = later
    let picture = try await desk.workspace.addFile(Data("a picture".utf8), name: "Cafe\u{301}.png", type: "public.png", size: (width: 4, height: 3))
    let icon = try await desk.workspace.addFile(Data("an icon".utf8), name: "", type: "public.png").blob
    let body = try await desk.workspace.addFile(Data("a long version".utf8), name: "", type: "public.json").blob
    let only = try await desk.workspace.addFile(Data(repeating: 0, count: 300_000), name: "zeros", type: "public.data").blob
    blobs = [picture.blob, icon, body, only]
    try await desk.workspace.write { moment, transaction in
      var writer = Writer(moment: moment, picture: picture, icon: icon, body: body, only: only, later: later)
      try writer.write(&transaction)
    }
  }
}

private struct Writer {
  let moment: EditMoment
  let picture: FileReference
  let icon: BlobID
  let body: BlobID
  let only: BlobID
  let later: Bool

  /// The value with one more member in every object of it.
  private func newer(_ json: JSONValue) -> JSONValue {
    switch json {
    case .array(let elements): .array(elements.map(newer))
    case .object(let members): .object(members.mapValues(newer).merging(["later": ["kept": [1, true, .null, .string(FullWorkspace.words)]]]) { first, _ in first })
    default: json
    }
  }

  private func put(_ record: some FolioRecord, _ changes: [String: JSONValue] = [:], in transaction: inout WriteTransaction) throws {
    var fields = record.members.values.merging(changes) { $1 }
    if later { fields = fields.mapValues(newer) }
    _ = try transaction.set(record.ref, fields.merging(record.identityMembers) { $1 })
  }

  mutating func write(_ transaction: inout WriteTransaction) throws {
    let words = FullWorkspace.words
    let ranks = Rank.between(nil, nil, count: 64) ?? []
    let day = moment.today
    let (root, folder, database, row, trashed, related): (PageID, PageID, PageID, PageID, PageID, PageID) =
      (moment.newID(), moment.newID(), moment.newID(), moment.newID(), moment.newID(), moment.newID())
    let (view, template): (ViewID, TemplateID) = (moment.newID(), moment.newID())
    let tags: [TagID] = [moment.newID(), moment.newID(), moment.newID()]

    // Pages.
    var layout = PageLayout()
    (layout.font, layout.isFullWidth, layout.usesSmallText) = (.serif, true, true)
    var page = PageRecord(
      id: root, createdAt: moment.millis - 5000, title: words, icon: .symbol("star.fill", .teal), cover: .image(picture, offset: 125),
      place: PagePlace(.page(folder), rank: .first),
      summary: words, editedAt: moment.millis, layout: layout)
    (page.favorite, page.isLocked) = (.first, true)
    try put(page, in: &transaction)
    try put(
      PageRecord(id: folder, variant: .folder, createdAt: 0, title: "Folder", icon: .emoji("\u{1F331}"), cover: .color(.pink), place: PagePlace(.workspace, rank: .first)),
      in: &transaction)
    for (index, id) in [database, related].enumerated() {
      let place = PagePlace(.page(root), rank: ranks[index])
      try put(PageRecord(id: id, variant: .database, createdAt: moment.millis, title: "Database \(index)", icon: .image(icon), place: place), in: &transaction)
    }
    try put(PageRecord(id: row, createdAt: moment.millis, title: "Row", place: PagePlace(.database(database), rank: .first)), in: &transaction)
    var gone = PageRecord(id: trashed, createdAt: moment.millis, title: "Trashed", place: PagePlace(.page(root), rank: ranks[2]))
    gone.trashedAt = moment.millis
    try put(gone, in: &transaction)

    // Blocks.
    var attributes = BlockAttributes()
    let mention = RichText([
      InlineSpan(words, InlineStyle(marks: [.bold, .italic, .underline, .strikethrough, .code], color: .red, highlight: .yellow, target: .url("https://example.com/?q=\u{E9}"))),
      InlineSpan("Row", InlineStyle(target: .page(row))), InlineSpan("day", InlineStyle(target: .date(DateValue(day, minute: 61, end: day.adding(days: 3), endMinute: 5)))),
    ])
    (attributes.color, attributes.isToggleable, attributes.icon, attributes.language, attributes.wrapsLines) = (.green, true, .emoji("\u{1F4A1}"), "swift", true)
    (attributes.file, attributes.caption, attributes.widthPermille, attributes.alignment, attributes.columnPermille) = (picture, mention, 500, .trailing, 333)
    (attributes.url, attributes.linkTitle, attributes.linkSummary) = ("https://example.com", "Title", "Summary")
    (attributes.tableColumns, attributes.hasHeaderRow, attributes.hasHeaderColumn) = ([TableColumn(id: "a", width: 90), TableColumn(id: "b")], true, true)
    (attributes.cells, attributes.page, attributes.view, attributes.template) = (["a": mention, "b": "two"], database, view, template)
    attributes.condition = TemplateCondition(key: "kind", .contains, "x")
    var parents = [BlockType: BlockID]()
    var last: BlockID?
    for (index, type) in BlockType.allCases.enumerated() {
      let id: BlockID = moment.newID()
      parents[type] = id
      let place = BlockPlace(page: root, parent: type.requiredParent.flatMap { parents[$0] }, rank: ranks[index])
      let text = type.hasText ? BlockText(mention, version: TextVersion([moment.device: 3, "other": 2])) : nil
      let versions: JSONValue = ["caption": ["other": 4], "cells": ["a": [moment.device: 1]]]
      var stored = attributes.members
      stored[AttributeMember.versions] = versions
      try put(
        BlockRecord(id: id, place: place, type: .known(type), text: text, attributes: attributes, isChecked: true), [BlockField.attributes.rawValue: .object(stored)],
        in: &transaction)
      last = id
    }
    if later {
      let block = BlockRecord(id: moment.newID(), place: BlockPlace(page: root, rank: ranks[40]), type: .known(.paragraph), text: BlockText("later"))
      try put(block, ["type": "hologram", "attributes": ["scan": .string(only.description), "of": .string(row.text)]], in: &transaction)
    }

    // Tags, not in the order of their ids.
    for (index, tag) in tags.enumerated() {
      try put(TagRecord(id: tag, name: "tag \(index)", color: .purple), later && index == 0 ? ["color": "ultraviolet"] : [:], in: &transaction)
    }
    for (index, tag) in tags.reversed().enumerated() { try put(PageTagRecord(page: root, tag: tag, addedAt: moment.millis - 100 + Int64(index)), in: &transaction) }

    // A database.
    var config = PropertyConfig()
    (config.numberStyle, config.decimals, config.currency, config.relatedDatabase, config.limitsToOne) = (.currency, 2, "EUR", related, true)
    (config.rollupField, config.rollupFunction, config.formula, config.includesTime) = (.title, .percentFilled, "1 + 1", true)
    var properties = [PropertyID]()
    for (index, type) in PropertyType.allCases.enumerated() {
      let id: PropertyID = moment.newID()
      properties.append(id)
      config.rollupRelation = properties.first
      if type == .formula { config.formula = "prop(\"\(properties[0].text)\")" }
      try put(PropertyRecord(id: id, database: database, name: type.rawValue, type: type, config: config, rank: ranks[index]), in: &transaction)
    }
    let mirror = PropertyRecord(id: moment.newID(), database: related, name: "Back", type: .relation, rank: .first)
    config.mirrors = properties[PropertyType.allCases.firstIndex(of: .relation) ?? 0]
    try put(mirror, ["config": config.stored], in: &transaction)
    // Choices of every property, since one whose type was changed keeps them.
    var options = [OptionID]()
    for (index, property) in properties.enumerated() {
      for group in StatusGroup.allCases {
        let id: OptionID = moment.newID()
        options.append(id)
        let changes: [String: JSONValue] = later && index == 0 ? ["color": "ultraviolet", "group": "paused"] : [:]
        try put(OptionRecord(id: id, property: property, name: "\(group) \(index)", color: .blue, group: group, rank: ranks[index]), changes, in: &transaction)
      }
    }
    let values: [CellValue?] = [
      .text(mention), .number(Decimal(string: "-12345678901234567890.123456789") ?? 0), .option(options[6]), .options([options[9], options[10]]), .option(options[12]),
      .date(DateValue(day, minute: 0, end: day.adding(days: 1), endMinute: 1439)), .checkbox(true), .url("https://example.com"), .email("a@example.com"), .phone("+1 555 0100"),
      .files([picture, FileReference(blob: only, name: "zeros", type: "public.data", bytes: 300_000)]), .relation([row, root]), .unknown(["scan": [.string(only.description)]]),
      nil,
      .option(options[42]),
    ]
    for (property, value) in zip(properties, values) { try put(CellRecord(row: row, property: property, value: value), value == nil ? ["value": .null] : [:], in: &transaction) }

    // Views.
    let first = FieldKey.property(properties[0])
    let filter = FilterNode.all([
      .any([
        .condition(FilterCondition(first, .contains, .text(words))), .condition(FilterCondition(.property(properties[1]), .greater, .number(3))),
        .condition(FilterCondition(.property(properties[2]), .equals, .options([options[6]]))), .condition(FilterCondition(.tags, .contains, .tags([tags[0]]))),
        .condition(FilterCondition(.property(properties[11]), .contains, .pages([root]))), .condition(FilterCondition(.property(properties[6]), .equals, .flag(true))),
      ]),
      .condition(FilterCondition(.created, .before, .day(day))), .condition(FilterCondition(.edited, .onOrAfter, .relativeDay(.weekAgo))),
      .condition(FilterCondition(.created, .within, .span(.pastMonth))), .condition(FilterCondition(.title, .isNotEmpty)),
    ])
    var look = ViewOptions()
    (look.cardSize, look.preview, look.dateField, look.endField, look.timelineScale, look.wrapsCells) = (.large, .files(properties[10]), .created, first, .quarter, true)
    look.calculations = [first: .countAll]
    for (index, layout) in ViewLayout.allCases.enumerated() {
      let sorts = [SortRule(first, ascending: false), SortRule(.tags)]
      let grouping = GroupingRule(.property(properties[4]), granularity: .week, hidesEmpty: true, hidden: ["option:\(options[12].text)"])
      let columns = [ViewColumn(first, visible: false, width: 120), ViewColumn(.title)]
      try put(
        ViewRecord(
          id: index == 0 ? view : moment.newID(), database: database, name: "\(layout)", layout: layout, filter: filter, sorts: sorts, grouping: grouping, columns: columns,
          options: look,
          rank: ranks[index]), later && index == 1 ? ["layout": "globe"] : [:], in: &transaction)
    }

    // Templates.
    for (index, variant) in TemplateVariant.allCases.enumerated() {
      let page: PageID = moment.newID()
      let id: TemplateID = index == 0 ? template : moment.newID()
      let form = FormFieldType.allCases.map {
        FormField(key: $0.rawValue, label: words, type: $0, help: "Help", required: true, choices: ["one", "two"], defaultText: "{{today}}")
      }
      let rule = RecurrenceRule(.weekly, every: 2, weekdays: [1, 5], start: day, end: day.adding(days: 90))
      try put(
        TemplateRecord(
          id: id, variant: variant, root: page, database: index == 0 ? database : nil, name: "\(variant)", icon: .image(icon), summary: words, form: form, recurrence: rule,
          destination: root,
          rank: ranks[index]), in: &transaction)
      let record = PageRecord(
        id: page, variant: variant == .database ? .database : .page, createdAt: moment.millis, title: "\(variant)", place: PagePlace(.template(id), rank: .first))
      try put(record, in: &transaction)
      try put(BlockRecord(id: moment.newID(), place: BlockPlace(page: page, rank: .first), type: .known(.paragraph), text: BlockText(mention)), in: &transaction)
    }

    // History.
    for (index, reason) in VersionReason.allCases.enumerated() {
      let content: VersionRecord.Body = index == 0 ? .blob(body) : .inline(["blocks": [["text": .string(words)]]])
      try put(
        VersionRecord(
          id: moment.newID(), page: root, createdAt: moment.millis, reason: reason, name: "Name", title: words, digest: sha256Hex("\(index)"), blockCount: 7,
          attachments: [picture.blob, icon],
          body: content, blobBytes: index == 0 ? 14 : nil), later && index == 1 ? ["reason": "cloud"] : [:], in: &transaction)
    }
    for place in [nil, AttributePlace.caption, .cell(column: "a"), .unknown(["footnote": 3])] {
      try put(ConflictRecord(id: moment.newID(), page: root, block: last ?? moment.newID(), place: place, text: mention, keptAt: moment.millis), in: &transaction)
    }
    try put(SettingsRecord(name: words, icon: .image(icon), weekStart: 7, trashDays: 90, starterAdded: true, quickNoteTemplate: template), in: &transaction)

    // One removed record of every kind that can be.
    let removed: [any RemovableFolioRecord] = [
      BlockRecord(id: moment.newID(), place: BlockPlace(page: root, rank: ranks[41]), type: .known(.quote), text: BlockText("removed", version: TextVersion(["other": 1]))),
      TagRecord(id: moment.newID(), name: "removed"), PageTagRecord(page: row, tag: tags[1], addedAt: 1),
      PropertyRecord(id: moment.newID(), database: database, name: "removed", type: .text, rank: ranks[50]),
      OptionRecord(id: moment.newID(), property: properties[2], name: "removed", rank: ranks[50]),
      ViewRecord(id: moment.newID(), database: database, name: "removed", layout: .list, rank: ranks[50]),
      ConflictRecord(id: moment.newID(), page: root, block: last ?? moment.newID(), text: "removed", keptAt: 1),
    ]
    let seen: JSONValue = ["seen": ["other": 1], "attributes": [:]]
    for record in removed { try put(record, [CommonField.removed.rawValue: record is BlockRecord ? seen : true], in: &transaction) }
    // Restoring says from when it counts as removed, which here is this moment.
    let left = TemplateRecord(id: moment.newID(), variant: .page, root: moment.newID(), name: "removed", rank: ranks[50])
    try put(left, [CommonField.removed.rawValue: CommonField.removed(["by": "other"], restoredAt: moment.millis)], in: &transaction)
  }
}
