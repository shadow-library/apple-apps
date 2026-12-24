/// The fewest removals and additions that turn one list into another (Myers' greedy algorithm), which leaves their longest common subsequence in place.
enum EditScript {
  /// A stretch both lists have, or one that `old` has where `new` has another; either side of the latter may be empty.
  struct Run: Equatable {
    var old: Range<Int>
    var new: Range<Int>
    var isSame: Bool
  }

  /// Runs in order that cover both lists, changed ones never next to one another. Nil when it takes more than `limit` changes, since the work and the memory
  /// grow with their number.
  static func runs(_ old: [Int], _ new: [Int], limit: Int) -> [Run]? {
    var head = 0
    while head < old.count, head < new.count, old[head] == new[head] { head += 1 }
    var tail = 0
    while tail < old.count - head, tail < new.count - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
    guard let middle = matches(Array(old[head..<(old.count - tail)]), Array(new[head..<(new.count - tail)]), limit: limit) else { return nil }
    let shifted = middle.map { Match(old: $0.old + head, new: $0.new + head, count: $0.count) }
    return runs(of: [Match(old: 0, new: 0, count: head)] + shifted + [Match(old: old.count - tail, new: new.count - tail, count: tail)])
  }

  private struct Match {
    var old: Int
    var new: Int
    var count: Int
  }

  private static func runs(of matches: [Match]) -> [Run] {
    var runs = [Run]()
    var (old, new) = (0, 0)
    for match in matches {
      if match.old > old || match.new > new { runs.append(Run(old: old..<match.old, new: new..<match.new, isSame: false)) }
      if match.count > 0 {
        if let last = runs.last, last.isSame {
          runs[runs.count - 1] = Run(old: last.old.lowerBound..<(match.old + match.count), new: last.new.lowerBound..<(match.new + match.count), isSame: true)
        } else {
          runs.append(Run(old: match.old..<(match.old + match.count), new: match.new..<(match.new + match.count), isSame: true))
        }
      }
      (old, new) = (match.old + match.count, match.new + match.count)
    }
    return runs
  }

  private static func matches(_ old: [Int], _ new: [Int], limit: Int) -> [Match]? {
    if old.isEmpty || new.isEmpty { return [] }
    let most = min(limit, old.count + new.count)
    guard abs(old.count - new.count) <= most else { return nil }
    let center = most + 1
    // How far into `old` the furthest path on each diagonal gets; a diagonal is a place in `old` less the one in `new`.
    var reach = [Int32](repeating: 0, count: 2 * most + 3)
    var trace = [[Int32]]()
    for changes in 0...most {
      for diagonal in stride(from: -changes, through: changes, by: 2) {
        let isAddition = diagonal == -changes || (diagonal != changes && reach[center + diagonal - 1] < reach[center + diagonal + 1])
        var x = isAddition ? Int(reach[center + diagonal + 1]) : Int(reach[center + diagonal - 1]) + 1
        while x < old.count, x - diagonal < new.count, old[x] == new[x - diagonal] { x += 1 }
        reach[center + diagonal] = Int32(x)
        if x >= old.count, x - diagonal >= new.count { return path(back: trace, from: (old.count, new.count)) }
      }
      trace.append(Array(reach[(center - changes)...(center + changes)]))
    }
    return nil
  }

  private static func path(back trace: [[Int32]], from end: (old: Int, new: Int)) -> [Match] {
    var matches = [Match]()
    var (x, y) = (end.old, end.new)
    for changes in stride(from: trace.count, to: 0, by: -1) {
      let before = trace[changes - 1]
      func reach(_ diagonal: Int) -> Int { Int(before[diagonal + changes - 1]) }
      let diagonal = x - y
      let isAddition = diagonal == -changes || (diagonal != changes && reach(diagonal - 1) < reach(diagonal + 1))
      let from = isAddition ? diagonal + 1 : diagonal - 1
      let start = isAddition ? reach(from) : reach(from) + 1
      if x > start { matches.append(Match(old: start, new: start - diagonal, count: x - start)) }
      x = reach(from)
      y = x - from
    }
    if x > 0 { matches.append(Match(old: 0, new: 0, count: x)) }
    return matches.reversed()
  }
}
