import ShadowCore
import ShadowStore

/// An option still to be made. Without a color it gets the next one in turn.
public struct OptionDraft: Hashable, Sendable {
  public var name: String
  public var color: FolioColor?
  public var group: StatusGroup?

  public init(_ name: String, color: FolioColor? = nil, group: StatusGroup? = nil) {
    self.name = name
    self.color = color
    self.group = group
  }

  /// One option for each part of the work, which a new status property starts with. The app gives the names.
  public static func statuses(todo: String, active: String, done: String) -> [OptionDraft] {
    [OptionDraft(todo, color: .gray, group: .todo), OptionDraft(active, color: .blue, group: .active), OptionDraft(done, color: .green, group: .done)]
  }
}

extension DatabaseEditing {
  func optionProperty(_ id: PropertyID) throws(FolioError) -> (property: PropertyRecord, options: OptionList) {
    let property = try property(id)
    guard property.type.known?.hasOptions == true else { throw .unknownOption(id) }
    return (property, OptionList(try reads.options(of: id)))
  }

  func makeOption(_ draft: OptionDraft, of property: PropertyRecord, after options: [OptionRecord]) throws(FolioError) -> OptionRecord {
    let colors = FolioColor.allCases
    return OptionRecord(
      id: moment.newID(), property: property.id, name: try DatabaseNames.clean(draft.name), color: draft.color ?? colors[options.count % colors.count],
      group: draft.group ?? (property.type == .status ? .todo : nil), rank: Rank.between(options.last?.rank, nil) ?? .first)
  }

  /// An option and its property, which can be changed.
  func option(_ id: OptionID, _ transaction: borrowing WriteTransaction) throws(FolioError) -> (option: OptionRecord, property: PropertyRecord, options: OptionList) {
    guard let option = try OptionRecord.read(id, in: transaction).live else { throw .absent(id.ref) }
    let property = try property(option.property)
    return (option, property, OptionList(try reads.options(of: property.id)))
  }

  /// Makes cells name options by id where they only hold their names, left from when the property was text, so that a name can change without emptying them.
  /// `ids` says what an option becomes.
  func settleCells(of property: PropertyRecord, naming options: OptionList, _ ids: [OptionID: OptionID], _ transaction: inout WriteTransaction) throws(FolioError) {
    guard let type = property.type.known, type.hasOptions else { return }
    for cell in try cells(of: property) {
      let current: [OptionID]
      let isStored: Bool
      switch cell.value {
      case .option(let id): (current, isStored) = ([id], true)
      case .options(let list): (current, isStored) = (list, true)
      default:
        guard case .options(let list) = CellConversion.value(of: cell.value, as: type, options: options) else { continue }
        (current, isStored) = (list, false)
      }
      guard current.contains(where: { ids[$0] != nil }) else { continue }
      let changed = CellRules.unique(current.map { ids[$0] ?? $0 })
      guard !isStored || changed != current else { continue }
      try write(type == .multiSelect || changed.count > 1 ? .options(changed) : changed.first.map { .option($0) }, of: property.id, in: cell.row, &transaction)
    }
  }
}

extension DatabaseWrites {
  /// The option of that name, made at the end when there is none; names that differ only in case are one.
  @discardableResult
  public func addOption(_ draft: OptionDraft, to property: PropertyID) async throws(FolioError) -> OptionID {
    try await edit { editing, transaction in
      let (property, options) = try editing.optionProperty(property)
      if let known = options.id(named: draft.name) { return known }
      let option = try editing.makeOption(draft, of: property, after: options.records)
      try option.create(in: &transaction)
      return option.id
    }
  }

  /// Cells keep the option, those included that hold its old name as words. A name another option has is refused; offer to merge the two.
  public func renameOption(_ id: OptionID, to name: String) async throws(FolioError) {
    try await edit { editing, transaction in
      let (option, property, options) = try editing.option(id, transaction)
      let name = try DatabaseNames.clean(name)
      guard name != option.name else { return }
      if let other = options.id(named: name), other != id { throw FolioError(.databaseNameTaken, "Another option has the name.") }
      try editing.settleCells(of: property, naming: options, [id: id], &transaction)
      try OptionRecord.edit(id, in: &transaction) { $0.name = name }
    }
  }

  public func recolorOption(_ id: OptionID, _ color: FolioColor) async throws(FolioError) {
    try await edit { editing, transaction in
      _ = try editing.option(id, transaction)
      try OptionRecord.edit(id, in: &transaction) { $0.color = color }
    }
  }

  /// Which part of the work an option of a status belongs to.
  public func setStatusGroup(_ group: StatusGroup, of id: OptionID) async throws(FolioError) {
    try await edit { editing, transaction in
      _ = try editing.option(id, transaction)
      try OptionRecord.edit(id, in: &transaction) { $0.group = group }
    }
  }

  public func moveOption(_ id: OptionID, to spot: ListSpot<OptionID>) async throws(FolioError) {
    try await edit { editing, transaction in
      let (_, _, options) = try editing.option(id, transaction)
      for (id, rank) in RankPlan.moving([id], to: spot, in: options.records.map { ($0.id, $0.rank) }) { try OptionRecord.edit(id, in: &transaction) { $0.rank = rank } }
    }
  }

  /// Cells keep naming it and just do not show it, so that `restoreOption` brings it back everywhere.
  public func deleteOption(_ id: OptionID) async throws(FolioError) {
    try await edit { editing, transaction in
      _ = try editing.option(id, transaction)
      try OptionRecord.remove(id, in: &transaction)
    }
  }

  /// Returns the option under the name it has now.
  @discardableResult
  public func restoreOption(_ id: OptionID) async throws(FolioError) -> OptionRecord {
    try await edit { editing, transaction in
      var restored = try OptionRecord.present(id, in: transaction)
      let property = try editing.property(restored.property)
      let options = OptionList(try editing.reads.options(of: property.id))
      if let other = options.id(named: restored.name), other != id { restored.name = DatabaseNames.free(restored.name, among: options.records.map(\.name)) }
      let name = restored.name
      try OptionRecord.edit(id, in: &transaction) { $0.name = name }
      try OptionRecord.restore(id, in: &transaction)
      return restored
    }
  }

  /// Turns options into another one of the same property: in every cell, trashed rows included, and in the filters and hidden groups of its views.
  public func mergeOptions(_ ids: [OptionID], into target: OptionID) async throws(FolioError) {
    try await edit { editing, transaction in
      let (_, property, options) = try editing.option(target, transaction)
      let merged = CellRules.unique(ids).filter { $0 != target }
      guard merged.allSatisfy({ options[$0] != nil }) else { throw FolioError.unknownOption(property.id) }
      guard !merged.isEmpty else { return }
      let mapping = Dictionary(uniqueKeysWithValues: merged.map { ($0, target) })
      try editing.settleCells(of: property, naming: options, mapping, &transaction)
      for view in try editing.reads.views(of: property.database) {
        try ViewRecord.edit(view.id, in: &transaction) { view in
          view.filter = view.filter?.replacing(mapping)
          view.grouping?.hidden.removeAll { hidden in merged.contains { $0.text == hidden } }
        }
      }
      for id in merged { try OptionRecord.remove(id, in: &transaction) }
    }
  }
}

extension FilterNode {
  func replacing(_ options: [OptionID: OptionID]) -> FilterNode {
    switch self {
    case .all(let nodes): return .all(nodes.map { $0.replacing(options) })
    case .any(let nodes): return .any(nodes.map { $0.replacing(options) })
    case .unknown(let json): return .unknown(json.mappingStrings { text in OptionID(text).flatMap { options[$0]?.text } ?? text })
    case .condition(var condition):
      guard case .options(let ids) = condition.operand else { return self }
      condition.operand = .options(CellRules.unique(ids.map { options[$0] ?? $0 }))
      return .condition(condition)
    }
  }
}
