import ShadowCore

/// A row on the days it lasts, whatever properties say so.
public struct DatedRow: Sendable, Equatable, Identifiable {
  public let id: PageID
  public let first: CivilDate
  /// Never before `first`.
  public let last: CivilDate
  /// Minutes since midnight; nil for a whole day.
  public let startMinute: Int?

  public init(_ id: PageID, _ first: CivilDate, to last: CivilDate? = nil, startMinute: Int? = nil) {
    self.id = id
    self.first = first
    self.last = max(last ?? first, first)
    self.startMinute = startMinute
  }

  public var dayCount: Int { last.dayNumber - first.dayNumber + 1 }

  /// What a step in time moves: all of a row, or one end of it.
  public enum Part: Sendable {
    case whole, first, last
  }

  /// The days it has after a step. A row never gets shorter than a day.
  public func days(moving part: Part, by days: Int) -> ClosedRange<CivilDate> {
    switch part {
    case .whole: first.adding(days: days)...last.adding(days: days)
    case .first: min(first.adding(days: days), last)...last
    case .last: first...max(last.adding(days: days), first)
    }
  }
}

/// Rows split by whether they have a date, both in the view's order.
public struct DatedRows: Sendable, Equatable {
  public let dated: [DatedRow]
  public let undated: [PageID]

  public init(dated: [DatedRow], undated: [PageID] = []) {
    self.dated = dated
    self.undated = undated
  }

  /// `end` is the field a row ends by; without it, or where a row has none, the row lasts as long as its own date says.
  public init(_ rows: [DatabaseRow], from start: FieldKey, to end: FieldKey? = nil) {
    var dated = [DatedRow]()
    var undated = [PageID]()
    for row in rows {
      guard let date = Self.date(row[start]) else {
        undated.append(row.id)
        continue
      }
      dated.append(DatedRow(row.id, date.start, to: end.flatMap { Self.date(row[$0]) }?.lastDay ?? date.lastDay, startMinute: date.startMinute))
    }
    self.init(dated: dated, undated: undated)
  }

  private static func date(_ value: ComputedValue) -> DateValue? { value.elements.lazy.compactMap { if case .date(let date) = $0 { date } else { nil } }.first }
}

extension DatabaseSnapshot {
  /// The view's rows on their days. For the rows of one group pass them.
  public func datedRows(_ rows: [DatabaseRow]? = nil) -> DatedRows {
    DatedRows(rows ?? self.rows, from: dateField, to: endField)
  }
}

/// Gives spans the lowest lane that is free, so that no two in one lane share a day.
enum LanePacking {
  /// `spans` come in order of their first day.
  static func lanes(of spans: [ClosedRange<Int>]) -> (lanes: [Int], count: Int) {
    var lanes = [Int]()
    var taken = MinHeap<Busy>()
    var free = MinHeap<Int>()
    var count = 0
    for span in spans {
      while let first = taken.first, first.last < span.lowerBound {
        _ = taken.popFirst()
        free.insert(first.lane)
      }
      let lane = free.popFirst() ?? count
      if lane == count { count += 1 }
      taken.insert(Busy(last: span.upperBound, lane: lane))
      lanes.append(lane)
    }
    return (lanes, count)
  }

  private struct Busy: Comparable {
    let last: Int
    let lane: Int

    static func < (first: Busy, second: Busy) -> Bool { (first.last, first.lane) < (second.last, second.lane) }
  }
}

private struct MinHeap<Element: Comparable> {
  private var elements = [Element]()

  var first: Element? { elements.first }

  mutating func insert(_ element: Element) {
    elements.append(element)
    var child = elements.count - 1
    while child > 0, elements[child] < elements[(child - 1) / 2] {
      elements.swapAt(child, (child - 1) / 2)
      child = (child - 1) / 2
    }
  }

  mutating func popFirst() -> Element? {
    guard let first = elements.first, let last = elements.popLast() else { return nil }
    guard !elements.isEmpty else { return first }
    elements[0] = last
    var parent = 0
    while let child = [2 * parent + 1, 2 * parent + 2].filter(elements.indices.contains).min(by: { elements[$0] < elements[$1] }), elements[child] < elements[parent] {
      elements.swapAt(child, parent)
      parent = child
    }
    return first
  }
}
