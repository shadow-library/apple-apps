import Foundation

/// Works out moves inside one list, where the core wants to know what comes right before the item afterwards.
nonisolated enum ListOrder {
  enum Step {
    case up, down
  }

  /// The items as they stand after one was dropped on another and took its place; nil when that changes nothing.
  static func moving<ID: Equatable>(_ id: ID, onto target: ID, in ids: [ID]) -> [ID]? {
    guard id != target, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return nil }
    var moved = ids
    moved.remove(at: from)
    moved.insert(id, at: to)
    return moved
  }

  static func moving<ID: Equatable>(_ id: ID, _ step: Step, in ids: [ID]) -> [ID]? {
    guard let index = ids.firstIndex(of: id) else { return nil }
    let neighbor = step == .up ? index - 1 : index + 1
    return ids.indices.contains(neighbor) ? moving(id, onto: ids[neighbor], in: ids) : nil
  }

  /// A list's own move, whose destination counts the items before it moved.
  static func moving<Item>(_ items: [Item], from sources: IndexSet, to destination: Int) -> [Item] {
    let moved = sources.map { items[$0] }
    let before = destination - sources.count { $0 < destination }
    var rest = items.indices.filter { !sources.contains($0) }.map { items[$0] }
    rest.insert(contentsOf: moved, at: before)
    return rest
  }

  static func canMove<ID: Equatable>(_ id: ID, _ step: Step, in ids: [ID]) -> Bool { step == .up ? ids.first != id : ids.last != id }

  /// What the item comes right after; nil when it is first.
  static func predecessor<ID: Equatable>(of id: ID, in ids: [ID]) -> ID? {
    guard let index = ids.firstIndex(of: id), index > ids.startIndex else { return nil }
    return ids[index - 1]
  }
}
