import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Writes values into rows within one write: checked and made to fit, links kept on the one side of a relation that holds them, and every change noted for undo.
struct CellWriter {
  let editing: DatabaseEditing
  private(set) var patch = RowPatch()
  private var pages: [PageID: PageRecord?] = [:]
  private var shapes: [PageID: DatabaseShape] = [:]
  private var sides: [PropertyID: (near: PropertyRecord?, far: [PropertyRecord])] = [:]
  /// The links this write changed, by property and row, which the index does not show yet.
  private var links: [PropertyID: [PageID: [PageID]]] = [:]
  private var titles: [PageID: [String: PageID]] = [:]
  private var tags: [String: TagID]?

  init(_ editing: DatabaseEditing) {
    self.editing = editing
  }

  mutating func set(_ value: CellValue?, of field: FieldKey, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    let (page, shape) = try self.row(row, transaction)
    switch field {
    case .title: try setTitle(value.map { CellConversion.plainText(of: $0, options: .empty) } ?? "", of: page, &transaction)
    case .created, .edited, .tags: throw .computedField(field)
    case .property(let id):
      let property = try self.property(id, in: shape)
      guard property.type != .relation else { return try setLinks(value, of: property, in: row, &transaction) }
      let stored = try self.stored(id, in: row, transaction)
      try put(try CellRules.normalized(value, for: property, options: shape.options(of: id), keeping: stored), of: id, in: row, &transaction)
    }
  }

  /// Once, after everything else.
  func finish(_ transaction: inout WriteTransaction) throws(FolioError) {
    for row in Set(patch.entries.filter(\.change.isEdit).map(\.row)).sorted() { try PageRecord.edit(row, in: &transaction) { $0.touch(at: editing.moment.millis) } }
  }

  mutating func addRow(_ title: String, at rank: Rank, to database: PageID, _ transaction: inout WriteTransaction) throws(FolioError) -> PageID {
    let now = editing.moment.millis
    let page = PageRecord(id: editing.moment.newID(), createdAt: now, title: Self.line(title), place: PagePlace(.database(database), rank: rank))
    try page.create(in: &transaction)
    pages[page.id] = .some(page)
    patch.entries.append(RowPatch.Entry(row: page.id, change: .trash(before: now, after: nil)))
    return page.id
  }

  /// Fills the cells that are still empty.
  mutating func apply(_ presets: RowPresets, to row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    for (property, value) in presets.cells.sorted(by: { $0.key < $1.key }) where try stored(property, in: row, transaction) == nil {
      try set(value, of: .property(property), in: row, &transaction)
    }
    for tag in presets.tags { try setTag(tag, true, on: row, &transaction) }
  }

  mutating func trash(_ row: PageID, at time: Int64?, _ transaction: inout WriteTransaction) throws(FolioError) {
    guard var page = try page(row, transaction), case .database = page.place.container else { throw .notARow(row) }
    guard (page.trashedAt == nil) != (time == nil) else { return }
    patch.entries.append(RowPatch.Entry(row: row, change: .trash(before: page.trashedAt, after: time)))
    page.trashedAt = time
    try PageRecord.edit(row, in: &transaction) { $0.trashedAt = time }
    pages[row] = .some(page)
  }

  private static func line(_ title: String) -> String { title.split(whereSeparator: \.isNewline).joined(separator: " ") }
}

// Rows and their columns.
extension CellWriter {
  private mutating func page(_ id: PageID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> PageRecord? {
    if let known = pages[id] { return known }
    let page = try PageRecord.read(id, in: transaction).live
    pages[id] = .some(page)
    return page
  }

  /// A row and its database's columns; a locked row is refused.
  mutating func row(_ id: PageID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> (page: PageRecord, shape: DatabaseShape) {
    guard let page = try page(id, transaction), case .database(let database) = page.place.container else { throw .notARow(id) }
    guard !page.isLocked else { throw FolioError(.databaseLocked, "The row \(id) is locked.") }
    return (page, try shape(of: database))
  }

  mutating func shape(of database: PageID) throws(FolioError) -> DatabaseShape {
    if let known = shapes[database] { return known }
    let shape = try editing.reads.shape(of: database)
    shapes[database] = shape
    return shape
  }

  func property(_ id: PropertyID, in shape: DatabaseShape) throws(FolioError) -> PropertyRecord {
    guard let property = shape[id] else { throw .absent(id.ref) }
    return property
  }

  func stored(_ property: PropertyID, in row: PageID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> CellValue? {
    try CellRecord.read(.cell(row: row, property), in: transaction).entry?.record.value
  }

  private mutating func put(_ value: CellValue?, of property: PropertyID, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    let before = try stored(property, in: row, transaction)
    guard before != value else { return }
    try editing.write(value, of: property, in: row, &transaction)
    patch.entries.append(RowPatch.Entry(row: row, change: .cell(property, before: before, after: value)))
    if case .relation(let pages) = value { links[property, default: [:]][row] = pages } else if case .relation = before { links[property, default: [:]][row] = [] }
  }

  private mutating func setTitle(_ title: String, of page: PageRecord, _ transaction: inout WriteTransaction) throws(FolioError) {
    let title = Self.line(title)
    guard page.title != title else { return }
    try PageRecord.edit(page.id, in: &transaction) { $0.title = title }
    patch.entries.append(RowPatch.Entry(row: page.id, change: .title(before: page.title, after: title)))
    var changed = page
    changed.title = title
    pages[page.id] = .some(changed)
  }
}

// Places.
extension CellWriter {
  /// Gives rows, and those that have to make room, their ranks in the owner's order. The rows' edited times stay.
  mutating func move(_ rows: [PageID], to spot: ListSpot<PageID>, in database: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    for row in rows { guard try page(row, transaction)?.place.container == .database(database) else { throw .notARow(row) } }
    for (row, rank) in RankPlan.moving(rows, to: spot, in: try editing.ranks(ofRowsIn: database)) { try setRank(rank, of: row, &transaction) }
  }

  mutating func setRank(_ rank: Rank, of row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    guard var page = try page(row, transaction), page.place.rank != rank else { return }
    patch.entries.append(RowPatch.Entry(row: row, change: .rank(before: page.place.rank, after: rank)))
    page.place.rank = rank
    let place = page.place
    try PageRecord.edit(row, in: &transaction) { $0.place = place }
    pages[row] = .some(page)
  }
}

// Relations.
extension CellWriter {
  private mutating func sides(of property: PropertyRecord) throws(FolioError) -> (near: PropertyRecord?, far: [PropertyRecord]) {
    if let known = sides[property.id] { return known }
    let found = (near: try editing.reads.nearSide(of: property), far: try editing.reads.farSides(of: property))
    sides[property.id] = found
    return found
  }

  /// Whether a relation into `database` can name the page now. Links to pages that it cannot are kept out of sight and outlive an edit, so that a page taken out
  /// of the trash has them again.
  private mutating func isLinkable(_ id: PageID, in database: PageID?, _ transaction: borrowing WriteTransaction) throws(FolioError) -> Bool {
    guard let page = try page(id, transaction), page.trashedAt == nil else { return false }
    return database == nil || page.place.container.parent == database
  }

  private mutating func setLinks(_ value: CellValue?, of property: PropertyRecord, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    var wanted = [PageID]()
    if case .relation(let pages) = try CellRules.normalized(value, for: property, options: .empty) { wanted = pages }
    let current = try links(of: property, in: row, transaction)
    let database = property.config.relatedDatabase
    for page in wanted where !current.contains(page) {
      guard try isLinkable(page, in: database, transaction) else { throw FolioError(.databaseInvalidLink, "\(page) is no row of the related database.") }
    }
    if let near = try sides(of: property).near {
      for page in current where !wanted.contains(page) { if try isLinkable(page, in: database, transaction) { try unlink(row, from: near, in: page, &transaction) } }
      for page in wanted where !current.contains(page) { try link(row, to: near, in: page, &transaction) }
      return
    }
    if !property.config.limitsToOne || wanted.isEmpty {
      for page in current where !wanted.contains(page) { if try !isLinkable(page, in: database, transaction) { wanted.append(page) } }
    }
    for page in wanted where !current.contains(page) { try makeRoom(for: page, in: property, besides: row, &transaction) }
    try putLinks(wanted, of: property, in: row, &transaction)
  }

  /// Adds or takes away one link, whichever side of the relation is asked. Nil turns it round.
  mutating func setLink(_ page: PageID, _ isOn: Bool? = nil, of property: PropertyID, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    let property = try self.property(property, in: try self.row(row, transaction).shape)
    guard property.type == .relation else { throw .invalidValue(property) }
    let current = try links(of: property, in: row, transaction)
    let isLinked = current.contains(page)
    guard isOn != isLinked else { return }
    guard !isLinked else {
      if let near = try sides(of: property).near { return try unlink(row, from: near, in: page, &transaction) }
      return try putLinks(current.filter { $0 != page }, of: property, in: row, &transaction)
    }
    try setLinks(.relation(property.config.limitsToOne ? [page] : current + [page]), of: property, in: row, &transaction)
  }

  /// The pages a row's cell names, or that name the row from the other side, those out of sight included.
  mutating func links(of property: PropertyRecord, in row: PageID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> [PageID] {
    if let near = try sides(of: property).near { return try rows(linking: row, through: near) }
    guard case .relation(let pages) = try stored(property.id, in: row, transaction) else { return [] }
    return pages
  }

  private func rows(linking target: PageID, through near: PropertyRecord) throws(FolioError) -> [PageID] {
    let sql = """
      SELECT c.owner FROM \(LinkTable.name) l JOIN \(IndexTable.name(of: .cell)) c ON c.key = l.source WHERE l.target = ? AND l.kind = ? AND c.parent = ? ORDER BY c.owner
      """
    let found = try editing.reads.run { database in try String.fetchAll(database, sql: sql, arguments: [target.text, LinkKind.relation.rawValue, near.id.text]) }
    let changed = links[near.id] ?? [:]
    return found.compactMap { PageID($0) }.filter { changed[$0] == nil } + changed.filter { $0.value.contains(target) }.keys.sorted()
  }

  private mutating func link(_ target: PageID, to near: PropertyRecord, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    _ = try self.row(row, transaction)
    try makeRoom(for: target, in: near, besides: row, &transaction)
    var pages = [PageID]()
    if !near.config.limitsToOne, case .relation(let current) = try stored(near.id, in: row, transaction) { pages = current }
    try putLinks(pages + [target], of: near, in: row, &transaction)
  }

  private mutating func unlink(_ target: PageID, from near: PropertyRecord, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    _ = try self.row(row, transaction)
    guard case .relation(let current) = try stored(near.id, in: row, transaction) else { return }
    try putLinks(current.filter { $0 != target }, of: near, in: row, &transaction)
  }

  /// Where the other side holds one link only, a new one replaces it.
  private mutating func makeRoom(for target: PageID, in near: PropertyRecord, besides row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    guard try sides(of: near).far.contains(where: \.config.limitsToOne) else { return }
    for other in try rows(linking: target, through: near) where other != row { try unlink(target, from: near, in: other, &transaction) }
  }

  private mutating func putLinks(_ pages: [PageID], of property: PropertyRecord, in row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    try put(pages.isEmpty ? nil : .relation(CellRules.unique(pages)), of: property.id, in: row, &transaction)
  }
}

// Options, tags and typed words.
extension CellWriter {
  /// Puts an option on every row or takes it off them. Nil takes it off when all of them have it.
  mutating func setOption(_ option: OptionID, _ isOn: Bool? = nil, of property: PropertyID, in rows: [PageID], _ transaction: inout WriteTransaction) throws(FolioError) {
    var current = [(row: PageID, options: [OptionID])]()
    var type: PropertyType?
    for row in CellRules.unique(rows) {
      let shape = try self.row(row, transaction).shape
      let property = try self.property(property, in: shape)
      guard property.type.known?.hasOptions == true, shape.options(of: property.id)[option] != nil else { throw .unknownOption(property.id) }
      type = property.type.known
      current.append((row, GroupValue.chosen(try stored(property.id, in: row, transaction), shape.options(of: property.id))))
    }
    let isOn = isOn ?? !current.allSatisfy { $0.options.contains(option) }
    for (row, options) in current where options.contains(option) != isOn {
      let kept = type == .multiSelect ? options.filter { $0 != option } : []
      try set(.options(isOn ? kept + [option] : kept), of: .property(property), in: row, &transaction)
    }
  }

  mutating func setTag(_ tag: TagID, _ isOn: Bool, on row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    _ = try self.row(row, transaction)
    let record = PageTagRecord(page: row, tag: tag, addedAt: editing.moment.millis)
    guard try (PageTagRecord.read(record.key, in: transaction).live != nil) != isOn else { return }
    if isOn, try editing.reads.tag(tag) == nil { throw .absent(tag.ref) }
    if isOn { try record.put(in: &transaction) } else { try PageTagRecord.remove(record.ref, in: &transaction) }
    patch.entries.append(RowPatch.Entry(row: row, change: .tag(tag, added: isOn)))
  }

  /// Writes what the owner typed or pasted. False, with nothing written, when the words do not fit. An option without a match is made.
  mutating func setText(_ text: String, of field: FieldKey, in row: PageID, locale: Locale, _ transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    if field == .tags { return try setTags(text, on: row, &transaction) }
    guard case .property(let id) = field else {
      try set(.text(RichText(text)), of: field, in: row, &transaction)
      return true
    }
    let shape = try self.row(row, transaction).shape
    let property = try self.property(id, in: shape)
    guard !text.allSatisfy(\.isWhitespace) else {
      try set(nil, of: field, in: row, &transaction)
      return true
    }
    let value: CellValue?
    switch property.type.known {
    case .number:
      let number = CellConversion.number(in: text, locale: locale)
      // In a column of percentages 25 means what 25% does.
      value = number.map { .number(property.config.numberStyle == .percent && !text.contains("%") ? $0 / 100 : $0) }
    case .select, .status: value = try .option(option(named: text, of: property, &transaction))
    case .multiSelect:
      var ids = shape.options(of: id).id(named: text).map { [$0] } ?? []
      if ids.isEmpty { for name in OptionList.names(in: text) { ids.append(try option(named: name, of: property, &transaction)) } }
      value = ids.isEmpty ? nil : .options(ids)
    case .relation: value = try rows(titled: text, for: property)
    case .files: value = nil
    default: value = .text(RichText(text))
    }
    guard let value else { return false }
    do throws(FolioError) {
      try set(value, of: field, in: row, &transaction)
      return true
    } catch {
      if error.reason == .databaseInvalidValue { return false }
      throw error
    }
  }

  private mutating func option(named name: String, of property: PropertyRecord, _ transaction: inout WriteTransaction) throws(FolioError) -> OptionID {
    let options = try shape(of: property.database).options(of: property.id)
    if let known = options.id(named: name) { return known }
    return try addOption(OptionDraft(name), to: property, &transaction)
  }

  mutating func addOption(_ draft: OptionDraft, to property: PropertyRecord, _ transaction: inout WriteTransaction) throws(FolioError) -> OptionID {
    try editing.requireUnlocked(property.database)
    let shape = try shape(of: property.database)
    let options = shape.options(of: property.id)
    let option = try editing.makeOption(draft, of: property, after: options.records)
    try option.create(in: &transaction)
    shapes[property.database] = DatabaseShape(
      id: shape.id, properties: shape.properties, options: shape.options.merging([property.id: OptionList(options.records + [option])]) { $1 })
    return option.id
  }

  /// The rows of the related database that have the titles, the whole text being one or its parts between commas.
  private mutating func rows(titled text: String, for property: PropertyRecord) throws(FolioError) -> CellValue? {
    guard let database = property.config.relatedDatabase else { return nil }
    if titles[database] == nil {
      let rows = try RowChoices.load(of: database, limit: .max, in: editing.reads).rows
      titles[database] = Dictionary(rows.map { (OptionList.key($0.label.title), $0.id) }) { first, _ in first }
    }
    let known = titles[database] ?? [:]
    if let whole = known[OptionList.key(text)] { return .relation([whole]) }
    let names = OptionList.names(in: text)
    let found = names.compactMap { known[OptionList.key($0)] }
    return found.count == names.count && !found.isEmpty ? .relation(found) : nil
  }

  private mutating func setTags(_ text: String, on row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    if tags == nil { tags = Dictionary(try editing.reads.tags().map { (OptionList.key($0.name), $0.id) }) { first, _ in first } }
    let known = tags ?? [:]
    let names = OptionList.names(in: text)
    let wanted = Set(names.compactMap { known[OptionList.key($0)] })
    guard wanted.count == names.count else { return false }
    try setTags(wanted, on: row, &transaction)
    return true
  }

  private mutating func setTags(_ wanted: Set<TagID>, on row: PageID, _ transaction: inout WriteTransaction) throws(FolioError) {
    let current = Set(try editing.reads.pageTags(of: row).map(\.tag))
    for tag in current.subtracting(wanted).sorted() { try setTag(tag, false, on: row, &transaction) }
    for tag in wanted.subtracting(current).sorted() { try setTag(tag, true, on: row, &transaction) }
  }

  /// Writes a copied cell: the pages, options or tags themselves where the column can hold them, else the words as `setText` reads them.
  mutating func setCell(_ cell: GridCell, of field: FieldKey, in row: PageID, locale: Locale, _ transaction: inout WriteTransaction) throws(FolioError) -> Bool {
    switch cell.value {
    case .tags(let ids) where field == .tags:
      var wanted = Set<TagID>()
      for tag in ids { if try editing.reads.tag(tag) != nil { wanted.insert(tag) } }
      guard !wanted.isEmpty else { break }
      try setTags(wanted, on: row, &transaction)
      return true
    case .pages(let ids):
      guard case .property(let id) = field else { break }
      let property = try self.property(id, in: try self.row(row, transaction).shape)
      guard property.type == .relation, let database = property.config.relatedDatabase else { break }
      var wanted = [PageID]()
      for page in ids { if try isLinkable(page, in: database, transaction) { wanted.append(page) } }
      guard !wanted.isEmpty else { break }
      try set(.relation(wanted), of: field, in: row, &transaction)
      return true
    case .options(let ids):
      guard case .property(let id) = field else { break }
      let property = try self.property(id, in: try self.row(row, transaction).shape)
      guard property.type == .multiSelect || (property.type.known?.hasOptions == true && ids.count == 1) else { break }
      var wanted = [OptionID]()
      for option in ids {
        // An option of another property stands for the one of its name here.
        guard let record = try OptionRecord.read(option, in: transaction).live else { continue }
        wanted.append(record.property == id ? option : try self.option(named: record.name, of: property, &transaction))
      }
      guard !wanted.isEmpty else { break }
      try set(.options(wanted), of: field, in: row, &transaction)
      return true
    default: break
    }
    return try setText(cell.text, of: field, in: row, locale: locale, &transaction)
  }
}

// Undo.
extension CellWriter {
  mutating func takeBack(_ undone: RowPatch, _ transaction: inout WriteTransaction) throws(FolioError) {
    // A row that goes back to the trash keeps what it says, for when it is brought back from there.
    let added = Set(undone.entries.compactMap { entry in if case .trash(_, nil) = entry.change { entry.row } else { nil } })
    for entry in undone.entries.reversed() where !entry.change.isEdit || !added.contains(entry.row) {
      guard let page = try page(entry.row, transaction) else { continue }
      guard !entry.change.isEdit || !page.isLocked else { throw FolioError(.databaseLocked, "The row \(entry.row) is locked.") }
      switch entry.change {
      case .cell(let property, let before, let after):
        if try stored(property, in: entry.row, transaction) == after { try put(before, of: property, in: entry.row, &transaction) }
      case .title(let before, let after): if page.title == after { try setTitle(before, of: page, &transaction) }
      case .tag(let tag, let added):
        guard case .database = page.place.container else { continue }
        if !added, try editing.reads.tag(tag) == nil { continue }
        try setTag(tag, !added, on: entry.row, &transaction)
      case .rank(let before, let after): if page.place.rank == after { try setRank(before, of: entry.row, &transaction) }
      case .trash(let before, let after): if page.trashedAt == after, case .database = page.place.container { try trash(entry.row, at: before, &transaction) }
      }
    }
  }
}
