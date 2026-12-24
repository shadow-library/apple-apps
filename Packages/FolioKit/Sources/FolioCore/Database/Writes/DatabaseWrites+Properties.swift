import ShadowCore
import ShadowStore

/// A property still to be made. The name is made free with a number when another property has it.
public struct PropertyDraft: Sendable, Equatable {
  public var name: String
  public var type: PropertyType
  public var config: PropertyConfig
  /// For a select, multi-select or status, in order.
  public var options: [OptionDraft]

  public init(_ name: String, _ type: PropertyType, config: PropertyConfig = PropertyConfig(), options: [OptionDraft] = []) {
    self.name = name
    self.type = type
    self.config = config
    self.options = options
  }

  /// The name, or the name with a number after it, that none of the others is, whatever its case.
  public static func freeName(_ name: String, among others: some Sequence<String>) -> String { DatabaseNames.free(OptionList.clean(name), among: others) }
}

extension DatabaseEditing {
  func addProperty(
    _ draft: PropertyDraft, to database: PageID, at spot: ListSpot<PropertyID>, in view: ViewID?, besides names: [String] = [], _ transaction: inout WriteTransaction
  ) throws(FolioError) -> PropertyID {
    try requireUnlocked(database)
    let siblings = try reads.properties(of: database)
    let plan = RankPlan(inserting: 1, spot, in: siblings.map { ($0.id, $0.rank) })
    let name = DatabaseNames.free(try DatabaseNames.clean(draft.name), among: siblings.map(\.name) + names)
    let property = PropertyRecord(id: moment.newID(), database: database, name: name, type: draft.type, config: draft.config, rank: plan.inserted[0])
    try property.create(in: &transaction)
    for (id, rank) in plan.shifted { try PropertyRecord.edit(id, in: &transaction) { $0.rank = rank } }
    if draft.type.hasOptions {
      var options = [OptionRecord]()
      for option in draft.options where OptionList(options).id(named: option.name) == nil { options.append(try makeOption(option, of: property, after: options)) }
      for option in options { try option.create(in: &transaction) }
    }
    if let view { try show(property.id, beside: spot, in: view, siblings, &transaction) }
    return property.id
  }

  /// Lists a new property in a view that would not show it there by itself.
  private func show(
    _ property: PropertyID, beside spot: ListSpot<PropertyID>, in view: ViewID, _ siblings: [PropertyRecord], _ transaction: inout WriteTransaction
  ) throws(FolioError) {
    guard let shown = try reads.view(view), shown.layout != .table || (spot != .last && !shown.columns.isEmpty) else { return }
    let (place, neighbor): (ListSpot<FieldKey>, FieldKey) =
      switch spot {
      case .first: (.after(.title), .title)
      case .last: (.last, .title)
      case .before(let id): (.before(.property(id)), .property(id))
      case .after(let id): (.after(.property(id)), .property(id))
      }
    var columns = shown.columns(listing: [neighbor], siblings)
    columns.insert(ViewColumn(.property(property)), at: place.index(in: columns.map(\.field)))
    let changed = columns
    try ViewRecord.edit(view, in: &transaction) { $0.columns = changed }
  }

  /// Gives each part of the work that no option belongs to the draft for it, or the option of that name while it belongs to no part itself.
  func complete(_ options: inout [OptionRecord], of property: PropertyRecord, with drafts: [OptionDraft], _ transaction: inout WriteTransaction) throws(FolioError) {
    let named = Dictionary(options.indices.map { (OptionList.key(options[$0].name), $0) }) { first, _ in first }
    for draft in drafts {
      guard let index = named[OptionList.key(draft.name)], options[index].group == nil else { continue }
      options[index].group = draft.group
      try OptionRecord.edit(options[index].id, in: &transaction) { $0.group = draft.group }
    }
    for var draft in drafts where !options.contains(where: { $0.group ?? .todo == draft.group ?? .todo }) {
      draft.name = DatabaseNames.free(draft.name, among: options.map(\.name))
      options.append(try addOption(draft, of: property, after: options, &transaction))
    }
  }

  func addOption(
    _ draft: OptionDraft, of property: PropertyRecord, after options: [OptionRecord], _ transaction: inout WriteTransaction
  ) throws(FolioError) -> OptionRecord {
    let option = try makeOption(draft, of: property, after: options)
    try option.create(in: &transaction)
    return option
  }

  func addOtherSide(
    of near: PropertyID, in database: PageID, to related: PageID, _ name: String, besides names: [String], _ transaction: inout WriteTransaction
  ) throws(FolioError) -> PropertyID {
    var draft = PropertyDraft(name, .relation)
    draft.config.relatedDatabase = database
    draft.config.mirrors = near
    return try addProperty(draft, to: related, at: .last, in: nil, besides: names, &transaction)
  }

  /// The links a property holds as its far side shows them: by the row they lead to, in the order of the rows that hold them.
  func links(from near: PropertyRecord) throws(FolioError) -> [PageID: [PageID]] {
    var links = [PageID: [PageID]]()
    guard let related = near.config.relatedDatabase else { return links }
    let rows = Set(try ranks(ofRowsIn: related).map(\.id))
    let cells = Dictionary(try cells(of: near).map { ($0.row, $0.value) }) { first, _ in first }
    for row in try ranks(ofRowsIn: near.database) {
      guard case .relation(let targets) = cells[row.id] else { continue }
      for target in targets where rows.contains(target) { links[target, default: []].append(row.id) }
    }
    return links
  }

  /// Gives the links a far side shows to the far side itself, which holds them from then on. With `mirroring` the former near side mirrors it in turn, so that a
  /// property brought back, or changed back to a relation, is two-way again with whatever links there are then.
  func handOver(from near: PropertyRecord, to far: PropertyRecord, mirroring: Bool, _ transaction: inout WriteTransaction) throws(FolioError) {
    let links = try links(from: near)
    // What the far side held before it became one is older than what the near side says.
    for row in Set(try cells(of: far).map(\.row)).union(links.keys).sorted() {
      try write(links[row].map { .relation($0) }, of: far.id, in: row, &transaction)
    }
    try PropertyRecord.edit(far.id, in: &transaction) { $0.config.mirrors = nil }
    try PropertyRecord.edit(near.id, in: &transaction) { $0.config.mirrors = mirroring ? far.id : nil }
  }
}

extension DatabaseWrites {
  /// Adds a property. In a view that is named it is shown at the same spot.
  @discardableResult
  public func addProperty(
    _ draft: PropertyDraft, to database: PageID, at spot: ListSpot<PropertyID> = .last, in view: ViewID? = nil
  ) async throws(FolioError) -> PropertyID {
    try await edit { editing, transaction in try editing.addProperty(draft, to: database, at: spot, in: view, &transaction) }
  }

  /// Refuses a name another property of the database has, whatever its case.
  public func renameProperty(_ id: PropertyID, to name: String) async throws(FolioError) {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      let name = try DatabaseNames.clean(name)
      let others = try editing.reads.properties(of: property.database).filter { $0.id != id }
      guard !others.contains(where: { OptionList.key($0.name) == OptionList.key(name) }) else { throw FolioError(.databaseNameTaken, "Another property has the name.") }
      try PropertyRecord.edit(id, in: &transaction) { $0.name = name }
    }
  }

  /// Cells stay as they are and are read as the new type, so changing back loses nothing. `makingOptions` adds the options that the cells' words ask for, as
  /// `OptionSuggestions` lists them. A property that becomes a status gets from `statuses` an option for each part of the work that has none, since rows grouped by
  /// the parts could not be moved into it.
  public func changeType(of id: PropertyID, to type: PropertyType, makingOptions: Bool = false, statuses: [OptionDraft] = []) async throws(FolioError) {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      guard property.type != type else { return }
      for far in try editing.reads.farSides(of: property) { try editing.handOver(from: property, to: far, mirroring: true, &transaction) }
      try PropertyRecord.edit(id, in: &transaction) { $0.type = .known(type) }
      guard type.hasOptions else { return }
      var changed = property
      changed.type = .known(type)
      let statuses = type == .status ? statuses : []
      var options = try editing.reads.options(of: id)
      let suggested = makingOptions ? OptionSuggestions(for: try editing.cells(of: property).map(\.value), as: type, OptionList(options)).names : []
      for name in suggested {
        let part = statuses.first { OptionList.key($0.name) == OptionList.key(name) }?.group
        options.append(try editing.addOption(OptionDraft(name, group: part), of: changed, after: options, &transaction))
      }
      try editing.complete(&options, of: changed, with: statuses, &transaction)
    }
  }

  /// Changes a property's number format, relation, rollup, formula or date settings. When a two-way relation is pointed at another database, the other side keeps
  /// the links it showed as its own.
  public func configureProperty(_ id: PropertyID, _ change: @Sendable (inout PropertyConfig) -> Void) async throws(FolioError) {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      var config = property.config
      change(&config)
      config.mirrors = property.config.mirrors
      if config.relatedDatabase != property.config.relatedDatabase {
        for far in try editing.reads.farSides(of: property) { try editing.handOver(from: property, to: far, mirroring: false, &transaction) }
        // Whatever a far side held before it became one led into the old database.
        if config.mirrors != nil { for cell in try editing.cells(of: property) { try editing.write(nil, of: id, in: cell.row, &transaction) } }
        config.mirrors = nil
      }
      let changed = config
      try PropertyRecord.edit(id, in: &transaction) { $0.config = changed }
    }
  }

  /// The order of the property list, of rows' own pages and of every table that does not order its columns itself.
  public func moveProperty(_ id: PropertyID, to spot: ListSpot<PropertyID>) async throws(FolioError) {
    try await edit { editing, transaction in
      let siblings = try editing.reads.properties(of: try editing.property(id).database)
      for (id, rank) in RankPlan.moving([id], to: spot, in: siblings.map { ($0.id, $0.rank) }) { try PropertyRecord.edit(id, in: &transaction) { $0.rank = rank } }
    }
  }

  /// A copy right after the original, with options and values of its own. The copy of a two-way relation is one-way and starts with the links the original shows.
  @discardableResult
  public func duplicateProperty(_ id: PropertyID, in view: ViewID? = nil) async throws(FolioError) -> PropertyID {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      var draft = PropertyDraft(property.name.isEmpty ? property.type.rawValue : property.name, property.type.known ?? .text, config: property.config)
      draft.config.mirrors = nil
      let copy = try editing.addProperty(draft, to: property.database, at: .after(id), in: view, &transaction)
      if case .unknown = property.type { try PropertyRecord.edit(copy, in: &transaction) { $0.type = property.type } }
      var options = [OptionID: OptionID]()
      for option in try editing.reads.options(of: id) {
        let own: OptionID = editing.moment.newID()
        options[option.id] = own
        try OptionRecord(id: own, property: copy, name: option.name, color: option.color, group: option.group, rank: option.rank).create(in: &transaction)
      }
      if let near = try editing.reads.nearSide(of: property) {
        for (row, links) in try editing.links(from: near) { try editing.write(.relation(links), of: copy, in: row, &transaction) }
      } else {
        for cell in try editing.cells(of: property) { try editing.write(cell.value.replacing(options), of: copy, in: cell.row, &transaction) }
      }
      return copy
    }
  }

  /// Removes a property from sight; its values stay for `restoreProperty`. The other side of a two-way relation goes with it, or stays as a relation of its own with
  /// all its links.
  public func deleteProperty(_ id: PropertyID, withOtherSide: Bool = false) async throws(FolioError) {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      var others = [PropertyRecord]()
      if let near = try editing.reads.nearSide(of: property) { others = [near] }
      for far in try editing.reads.farSides(of: property) {
        try editing.handOver(from: property, to: far, mirroring: true, &transaction)
        others.append(far)
      }
      for other in withOtherSide ? others : [] {
        try editing.requireUnlocked(other.database)
        try PropertyRecord.remove(other.id, in: &transaction)
      }
      try PropertyRecord.remove(id, in: &transaction)
    }
  }

  /// Brings a deleted property back with its values, and with it the other side of a two-way relation when that is deleted too.
  public func restoreProperty(_ id: PropertyID) async throws(FolioError) {
    try await edit { editing, transaction in
      let property = try PropertyRecord.present(id.ref, in: transaction).record
      var restored = [property]
      if property.type == .relation, let near = property.config.mirrors, let entry = try PropertyRecord.read(near, in: transaction).entry, entry.isRemoved {
        restored.append(entry.record)
      }
      for property in restored {
        try editing.requireUnlocked(property.database)
        let names = try editing.reads.properties(of: property.database).filter { $0.id != property.id }.map(\.name)
        try PropertyRecord.edit(property.id, in: &transaction) { if !$0.name.isEmpty { $0.name = DatabaseNames.free($0.name, among: names) } }
        try PropertyRecord.restore(property.id, in: &transaction)
      }
    }
  }

  /// A relation and its other side: a property of the related database that shows, and changes, the same links. Returns both, the one in `database` first.
  @discardableResult
  public func addTwoWayRelation(
    _ name: String, in database: PageID, to related: PageID, otherName: String, at spot: ListSpot<PropertyID> = .last, in view: ViewID? = nil
  ) async throws(FolioError) -> (near: PropertyID, far: PropertyID) {
    try await edit { editing, transaction in
      var draft = PropertyDraft(name, .relation)
      draft.config.relatedDatabase = related
      _ = try editing.database(related)
      let near = try editing.addProperty(draft, to: database, at: spot, in: view, &transaction)
      // The index does not show the first side yet, whose name the second one may not have in the same database.
      let names = related == database ? [try PropertyRecord.present(near.ref, in: transaction).record.name] : []
      return (near, try editing.addOtherSide(of: near, in: database, to: related, otherName, besides: names, &transaction))
    }
  }

  /// Gives a one-way relation its other side. Does nothing but return the other side when there is one.
  @discardableResult
  public func makeTwoWay(_ id: PropertyID, otherName: String) async throws(FolioError) -> PropertyID {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      guard property.type == .relation, let related = property.config.relatedDatabase else { throw FolioError.invalidValue(property) }
      if let near = try editing.reads.nearSide(of: property) { return near.id }
      if let far = try editing.reads.farSides(of: property).first { return far.id }
      // It holds its links itself, whatever it mirrored before.
      try PropertyRecord.edit(id, in: &transaction) { $0.config.mirrors = nil }
      return try editing.addOtherSide(of: id, in: property.database, to: related, otherName, besides: [], &transaction)
    }
  }

  /// Turns a two-way relation into two that no longer follow each other, each with the links it shows.
  public func separateSides(of id: PropertyID) async throws(FolioError) {
    try await edit { editing, transaction in
      let property = try editing.property(id)
      if let near = try editing.reads.nearSide(of: property) { return try editing.handOver(from: near, to: property, mirroring: false, &transaction) }
      for far in try editing.reads.farSides(of: property) { try editing.handOver(from: property, to: far, mirroring: false, &transaction) }
    }
  }
}
