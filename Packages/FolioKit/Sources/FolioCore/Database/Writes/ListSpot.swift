import ShadowCore

/// Where an item goes in a list the owner orders. Beside an item that is gone means last.
public enum ListSpot<ID: Hashable & Sendable>: Hashable, Sendable {
  case first
  case last
  case before(ID)
  case after(ID)

  func index(in ids: [ID]) -> Int {
    switch self {
    case .first: 0
    case .last: ids.count
    case .before(let id): ids.firstIndex(of: id) ?? ids.count
    case .after(let id): ids.firstIndex(of: id).map { $0 + 1 } ?? ids.count
    }
  }
}

extension RankPlan {
  init(inserting count: Int, _ spot: ListSpot<ID>, in siblings: [(id: ID, rank: Rank)]) {
    self.init(inserting: count, at: spot.index(in: siblings.map(\.id)), in: siblings)
  }

  /// New ranks for `moved`, which leave their places and go to a spot in their given order, and for whatever has to make room.
  static func moving(_ moved: [ID], to spot: ListSpot<ID>, in siblings: [(id: ID, rank: Rank)]) -> [(id: ID, rank: Rank)] {
    let known = Set(siblings.map(\.id))
    var seen = Set<ID>()
    let moved = moved.filter { known.contains($0) && seen.insert($0).inserted }
    // Beside one of the moved items is where that item stands: they gather there.
    let ids = siblings.map(\.id)
    let rest = siblings.filter { !seen.contains($0.id) }
    let index = ids[..<spot.index(in: ids)].count { !seen.contains($0) }
    guard rest[..<index].map(\.id) + moved + rest[index...].map(\.id) != ids else { return [] }
    let plan = RankPlan(inserting: moved.count, at: index, in: rest)
    return zip(moved, plan.inserted).map { ($0, $1) } + plan.shifted
  }
}
