import FolioCore
import Foundation

/// A filter while it is edited: the same tree as `FilterNode`, with an identity for each part, so that a field keeps its caret while the parts around it change.
nonisolated struct FilterDraft: Equatable {
  indirect enum Content: Equatable {
    case condition(FilterCondition)
    case group(Group)
    /// Something this version cannot edit, kept as it is.
    case kept(FilterNode)
  }

  struct Item: Identifiable, Equatable {
    let id: UUID
    var content: Content
  }

  struct Group: Equatable {
    var matchesAll = true
    var items: [Item] = []
  }

  var root: Group

  init(_ node: FilterNode? = nil) {
    switch node.map(Self.content) {
    case .group(let group): root = group
    case let content?: root = Group(items: [Item(id: UUID(), content: content)])
    case nil: root = Group()
    }
  }

  private static func content(of node: FilterNode) -> Content {
    if case .condition(let condition) = node { return .condition(condition) }
    if case .all(let nodes) = node { return .group(group(true, nodes)) }
    if case .any(let nodes) = node { return .group(group(false, nodes)) }
    return .kept(node)
  }

  private static func group(_ matchesAll: Bool, _ nodes: [FilterNode]) -> Group {
    Group(matchesAll: matchesAll, items: nodes.map { Item(id: UUID(), content: content(of: $0)) })
  }

  /// Nil when nothing is asked. A group without conditions is left out, since it would ask nothing.
  var node: FilterNode? { Self.node(of: root) }

  private static func node(of group: Group) -> FilterNode? {
    let nodes = group.items.compactMap { item in
      switch item.content {
      case .condition(let condition): FilterNode.condition(condition)
      case .group(let group): node(of: group)
      case .kept(let node): node
      }
    }
    guard !nodes.isEmpty else { return nil }
    return group.matchesAll ? .all(nodes) : .any(nodes)
  }

  var isEmpty: Bool { root.items.isEmpty }

  subscript(id: UUID) -> Item? { Self.find(id, in: root) }

  private static func find(_ id: UUID, in group: Group) -> Item? {
    for item in group.items {
      if item.id == id { return item }
      if case .group(let inner) = item.content, let found = find(id, in: inner) { return found }
    }
    return nil
  }

  /// `group` is the item that holds it; nil is the whole filter.
  mutating func add(_ condition: FilterCondition, to group: UUID?) {
    change(group) { $0.items.append(Item(id: UUID(), content: .condition(condition))) }
  }

  mutating func addGroup(with condition: FilterCondition, to group: UUID?) {
    change(group) { parent in
      let inner = Group(matchesAll: !parent.matchesAll, items: [Item(id: UUID(), content: .condition(condition))])
      parent.items.append(Item(id: UUID(), content: .group(inner)))
    }
  }

  /// Asks for another filter too.
  mutating func join(_ other: Group) {
    if !root.matchesAll, root.items.count > 1 { root = Group(items: [Item(id: UUID(), content: .group(root))]) }
    root.matchesAll = true
    if other.matchesAll || other.items.count == 1 { root.items += other.items } else { root.items.append(Item(id: UUID(), content: .group(other))) }
  }

  mutating func setMatchesAll(_ matchesAll: Bool, of group: UUID?) { change(group) { $0.matchesAll = matchesAll } }

  mutating func update(_ id: UUID, _ change: (inout FilterCondition) -> Void) {
    edit(id) { items, index in
      guard case .condition(var condition) = items[index].content else { return }
      change(&condition)
      items[index].content = .condition(condition)
    }
  }

  mutating func remove(_ id: UUID) {
    edit(id) { items, index in items.remove(at: index) }
    root = Self.pruned(root)
  }

  /// Takes out every condition this version can ask. What it cannot stays until it is taken out by itself.
  mutating func clear() { self = FilterDraft(node?.unknownPart) }
  var canClear: Bool { !isEmpty && node?.conditions.isEmpty != true }

  mutating func duplicate(_ id: UUID) {
    edit(id) { items, index in items.insert(Self.copy(of: items[index]), at: index + 1) }
  }

  mutating func move(_ id: UUID, by step: Int) {
    edit(id) { items, index in
      guard items.indices.contains(index + step) else { return }
      items.swapAt(index, index + step)
    }
  }

  private mutating func change(_ group: UUID?, _ change: (inout Group) -> Void) {
    guard let group else { return change(&root) }
    edit(group) { items, index in
      guard case .group(var inner) = items[index].content else { return }
      change(&inner)
      items[index].content = .group(inner)
    }
  }

  private mutating func edit(_ id: UUID, _ body: (inout [Item], Int) -> Void) { _ = Self.edit(id, in: &root, body) }

  private static func edit(_ id: UUID, in group: inout Group, _ body: (inout [Item], Int) -> Void) -> Bool {
    if let index = group.items.firstIndex(where: { $0.id == id }) {
      body(&group.items, index)
      return true
    }
    for index in group.items.indices {
      guard case .group(var inner) = group.items[index].content, edit(id, in: &inner, body) else { continue }
      group.items[index].content = .group(inner)
      return true
    }
    return false
  }

  /// A group that lost its last condition goes with it.
  private static func pruned(_ group: Group) -> Group {
    var group = group
    group.items = group.items.compactMap { item in
      guard case .group(let inner) = item.content else { return item }
      let kept = pruned(inner)
      return kept.items.isEmpty ? nil : Item(id: item.id, content: .group(kept))
    }
    return group
  }

  private static func copy(of item: Item) -> Item {
    guard case .group(let group) = item.content else { return Item(id: UUID(), content: item.content) }
    return Item(id: UUID(), content: .group(Group(matchesAll: group.matchesAll, items: group.items.map(copy))))
  }
}

/// What a condition becomes when its property or its comparison is changed.
nonisolated enum ConditionChange {
  static func new(for key: FieldKey, shape: ValueShape, offered: [FilterOperator]) -> FilterCondition {
    let comparison = offered.first ?? .isNotEmpty
    return FilterCondition(key, comparison, start(for: comparison.operandKind(for: shape)))
  }

  /// Keeps the comparison and what it compares with as far as the new property understands them.
  static func setField(_ key: FieldKey, shape: ValueShape, offered: [FilterOperator], of condition: inout FilterCondition) {
    guard key != condition.field else { return }
    condition.field = key
    setComparison(offered.contains(condition.comparison) ? condition.comparison : offered.first ?? .isNotEmpty, shape: shape, of: &condition)
    // Options and pages belong to the property they were chosen for.
    if case .options = condition.operand { condition.operand = .none }
    if case .pages = condition.operand { condition.operand = .none }
  }

  static func setComparison(_ comparison: FilterOperator, shape: ValueShape, of condition: inout FilterCondition) {
    condition.comparison = comparison
    let kind = comparison.operandKind(for: shape)
    if !fits(condition.operand, kind) { condition.operand = start(for: kind) }
  }

  private static func fits(_ operand: FilterOperand, _ kind: FilterOperandKind) -> Bool {
    switch operand {
    case .text: kind == .text
    case .number: kind == .number
    case .flag: kind == .flag
    case .options: kind == .options
    case .pages: kind == .pages
    case .tags: kind == .tags
    case .day, .relativeDay: kind == .day
    case .span: kind == .span
    case .none: ![.flag, .day, .span].contains(kind)
    }
  }

  private static func start(for kind: FilterOperandKind) -> FilterOperand {
    switch kind {
    case .flag: .flag(true)
    case .day: .relativeDay(.today)
    case .span: .span(.thisWeek)
    case .none, .text, .number, .options, .pages, .tags: .none
    }
  }
}

/// A filter as the parts shown one by one above the rows.
nonisolated enum FilterParts {
  static func shortened(_ words: String) -> String { words.count > 56 ? words.prefix(55) + "…" : words }

  /// Each part that all rows have to meet; a filter that asks for any of its parts is one.
  static func of(_ filter: FilterNode?) -> [FilterNode] {
    guard let filter else { return [] }
    if case .all(let nodes) = filter { return nodes }
    if case .any(let nodes) = filter, nodes.count == 1 { return nodes }
    return [filter]
  }

  static func removing(_ index: Int, from filter: FilterNode?) -> FilterNode? {
    var parts = of(filter)
    guard parts.indices.contains(index) else { return filter }
    parts.remove(at: index)
    return parts.isEmpty ? nil : .all(parts)
  }
}
