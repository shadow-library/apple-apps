import Foundation
import ShadowCore

/// What a new row starts with so that it shows where it was added: the group's value, what the view's filter asks for, and the first option of a status.
///
/// Of conditions joined by "any" the first that can be met is. A row can still end up hidden, as when a filter asks for a formula's value or that a text is not empty.
struct RowPresets {
  private(set) var cells: [PropertyID: CellValue] = [:]
  private(set) var tags: [TagID] = []
  private let shape: DatabaseShape
  private let names: ValueNames
  private let context: DatabaseContext
  private let title: String
  /// Fields the row must stay without, as in the group of those that have none.
  private var empty: Set<PropertyID> = []
  /// Fields that hold only a start, which a condition may still change.
  private var starts: Set<PropertyID> = []

  init(
    _ view: ViewRecord?, group: RowGroup.Key? = nil, title: String = "", given: [PropertyID: CellValue] = [:], shape: DatabaseShape, moment: EditMoment, in reads: IndexReads
  ) throws(FolioError) {
    self.shape = shape
    self.title = title
    context = DatabaseContext(moment, firstWeekday: 1, locale: Locale(identifier: "en_US_POSIX"))
    let operands = view?.filter?.conditions.map(\.operand) ?? []
    let pages = operands.reduce(into: Set<PageID>()) { pages, operand in if case .pages(let ids) = operand { pages.formUnion(ids) } }
    let labels = try reads.labels(of: pages).mapValues(\.label.title)
    names = ValueNames(options: shape.optionNames, pages: labels, tags: Dictionary(uniqueKeysWithValues: try reads.tags().map { ($0.id, $0.name) }))
    cells = given
    if let group, let rule = view?.grouping(in: shape) { try place(in: group, rule) }
    for property in shape.properties where property.type == .status && cells[property.id] == nil && !empty.contains(property.id) {
      guard let start = shape.options(of: property.id).records.first(where: { $0.group ?? .todo == .todo }) else { continue }
      cells[property.id] = .option(start.id)
      starts.insert(property.id)
    }
    if let filter = view?.filter { _ = meet(filter) }
  }

  private mutating func place(in group: RowGroup.Key, _ rule: GroupingRule) throws(FolioError) {
    switch (rule.field, group) {
    case (.tags, .tag(let tag)): tags = [tag]
    case (.property(let id), _):
      guard let property = shape[id], property.type.known?.isComputed == false, property.type != .files, cells[id] == nil else { return }
      if let cell = try GroupValue.cell(group, of: property, options: shape.options(of: id), today: context.today) { cells[id] = cell } else { empty.insert(id) }
    default: break
    }
  }

  /// Whether the row passes now, with whatever had to be set for it. Nil for what the filter leaves out, which says nothing about the row.
  private mutating func meet(_ node: FilterNode) -> Bool? {
    switch node {
    case .all(let nodes):
      var passes: Bool?
      for node in nodes { if let isMet = meet(node) { passes = isMet && passes ?? true } }
      return passes
    case .any(let nodes):
      var isAsked = false
      for node in nodes {
        var tried = self
        guard let isMet = tried.meet(node) else { continue }
        isAsked = true
        guard isMet else { continue }
        self = tried
        return true
      }
      return isAsked ? false : nil
    case .condition(let condition): return meet(condition)
    case .unknown: return nil
    }
  }

  private mutating func meet(_ condition: FilterCondition) -> Bool? {
    let type: PropertyType?
    let valueShape: ValueShape
    switch condition.field {
    case .title: (type, valueShape) = (nil, .text)
    case .tags: (type, valueShape) = (nil, .tags)
    case .created, .edited: (type, valueShape) = (nil, .date)
    case .property(let id):
      guard let property = shape[id] else { return nil }
      (type, valueShape) = (property.type.known, property.type.known?.shape ?? .unknown)
    case .unknown: return nil
    }
    guard let test = PreparedFilter.test(condition.comparison, condition.operand, on: valueShape, context, names) else { return nil }
    if test(value(of: condition.field, type)) { return true }
    switch condition.field {
    case .tags:
      guard case .tags(let ids) = condition.operand, let tag = ids.first(where: { names.tag($0) != nil }), test(.tags(tags + [tag])) else { return false }
      tags.append(tag)
      return true
    case .property(let id):
      guard let type, !type.isComputed, !empty.contains(id), cells[id] == nil || starts.contains(id) else { return false }
      let candidate = candidate(for: condition, type)
      guard test(CellConversion.value(of: candidate, as: type, options: shape.options(of: id))) else { return false }
      cells[id] = candidate
      starts.remove(id)
      return true
    case .title, .created, .edited, .unknown: return false
    }
  }

  private func value(of field: FieldKey, _ type: PropertyType?) -> ComputedValue {
    switch field {
    case .title: .words(title)
    case .tags: tags.isEmpty ? .empty : .tags(tags)
    case .created, .edited: .date(DateValue(context.today, minute: context.minute))
    case .property(let id): type.map { CellConversion.value(of: cells[id], as: $0, options: shape.options(of: id)) } ?? .empty
    case .unknown: .unsupported
    }
  }

  /// A value that could pass, the nearest one where a condition asks for more or less than something.
  private func candidate(for condition: FilterCondition, _ type: PropertyType) -> CellValue? {
    switch condition.operand {
    case .none: return nil
    case .text(let text): return type == .text ? .text(RichText(text)) : nil
    case .number(let number):
      switch condition.comparison {
      case .greater: return .number(number + 1)
      case .less: return .number(number - 1)
      default: return .number(number)
      }
    case .flag: return .checkbox(true)
    case .options(let ids):
      guard let id = ids.first(where: { names.option($0) != nil }) else { return nil }
      return type == .multiSelect ? .options([id]) : .option(id)
    case .pages(let ids): return ids.first { names.page($0) != nil }.map { .relation([$0]) }
    case .tags: return nil
    case .day(let day): return .date(DateValue(near(day, condition.comparison)))
    case .relativeDay(let day): return .date(DateValue(near(day.day(from: context.today), condition.comparison)))
    case .span: return .date(DateValue(context.today))
    }
  }

  private func near(_ day: CivilDate, _ comparison: FilterOperator) -> CivilDate {
    switch comparison {
    case .before: day.adding(days: -1)
    case .after: day.adding(days: 1)
    default: day
    }
  }
}

extension ViewRecord {
  /// What the view's rows are grouped by: its own rule while the field is there, else what a board falls back to.
  func grouping(in shape: DatabaseShape) -> GroupingRule? {
    if let grouping {
      let isThere =
        switch grouping.field {
        case .title, .created, .edited, .tags: true
        case .property(let id): shape[id] != nil
        case .unknown: false
        }
      if isThere { return grouping }
    }
    guard layout == .board, var fallback = ViewDefaults.grouping(shape.properties) else { return nil }
    if let grouping, grouping.field.isUnknown { fallback.hidden = grouping.hidden }
    return fallback
  }
}
