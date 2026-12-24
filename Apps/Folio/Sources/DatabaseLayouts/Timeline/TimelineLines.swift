import CoreGraphics
import FolioCore

/// One line of a timeline: a row with its bar, several rows that share it, or what stands between them.
nonisolated struct TimelineLine: Identifiable, Equatable {
  enum ID: Hashable, Sendable {
    case item(GridLine.ID)
    case lane(RowGroup.Key?, Int)
  }

  let id: ID
  var row: DatabaseRow?
  var group: RowGroup?
  var bars: [TimelineLayout.Bar] = []

  /// The group its rows stand in.
  var key: RowGroup.Key? {
    switch id {
    case .item(.group(let key)): key
    case .item(.row(let place)): place.group
    case .item(.adder(let key)), .lane(let key, _): key
    }
  }

  /// The rows on it, from the leading edge on.
  var places: [RowPlace] {
    switch id {
    case .item(.row(let place)): [place]
    case .lane(let key, _): bars.sorted { $0.offset < $1.offset }.map { RowPlace(row: $0.row, group: key) }
    default: []
    }
  }
}

/// The rows of a timeline for the days it covers, worked out once for each change.
struct TimelineData {
  let range: ClosedRange<CivilDate>
  let ticks: [TimelineLayout.Tick]
  let lines: [TimelineLine]
  let dates: [PageID: DatedRow]
  let rows: [PageID: DatabaseRow]
  let colors: [PageID: FolioColor]
  /// Every row that shows, in the order of the lines, and the line it is on.
  let places: [RowPlace]
  let sharesLanes: Bool
  let scale: TimelineScale
  private let positions: [RowPlace: Int]

  init(
    _ snapshot: DatabaseSnapshot, scale: TimelineScale, around day: CivilDate, firstWeekday: Int, sharesLanes: Bool, folded: Set<RowGroup.Key>, adds: Bool = true
  ) {
    let dated = snapshot.datedRows()
    let range = TimelineLayout.range(of: scale, around: day, firstWeekday: firstWeekday)
    let layout = { (rows: DatedRows) in TimelineLayout(rows, scale: scale, range: range, firstWeekday: firstWeekday, lanes: sharesLanes ? .shared : .separate) }
    let whole = layout(dated)
    self.range = range
    self.sharesLanes = sharesLanes
    self.scale = scale
    ticks = whole.ticks
    dates = Dictionary(dated.dated.map { ($0.id, $0) }) { first, _ in first }
    let shown = Dictionary(snapshot.rows.map { ($0.id, $0) }) { first, _ in first }
    rows = shown
    colors = snapshot.rowColors

    func rowLine(_ row: DatabaseRow, _ key: RowGroup.Key?, _ bars: [PageID: TimelineLayout.Bar]) -> TimelineLine {
      TimelineLine(id: .item(.row(RowPlace(row: row.id, group: key))), row: row, bars: bars[row.id].map { [$0] } ?? [])
    }
    func rowLines(_ rows: [DatabaseRow], _ key: RowGroup.Key?, _ placed: TimelineLayout) -> [TimelineLine] {
      guard sharesLanes else {
        let bars = Dictionary(placed.bars.map { ($0.row, $0) }) { first, _ in first }
        return rows.map { rowLine($0, key, bars) }
      }
      let lanes = Dictionary(grouping: placed.bars, by: \.lane)
      return (0..<placed.laneCount).map { TimelineLine(id: .lane(key, $0), bars: lanes[$0] ?? []) } + placed.undated.compactMap { shown[$0] }.map { rowLine($0, key, [:]) }
    }
    var lines = [TimelineLine]()
    if snapshot.groups.isEmpty {
      lines = rowLines(snapshot.rows, nil, whole)
      if adds { lines.append(TimelineLine(id: .item(.adder(nil)))) }
    } else {
      for group in snapshot.groups {
        lines.append(TimelineLine(id: .item(.group(group.key)), group: group))
        guard !folded.contains(group.key) else { continue }
        lines += rowLines(group.rows, group.key, sharesLanes ? layout(snapshot.datedRows(group.rows)) : whole)
        if adds { lines.append(TimelineLine(id: .item(.adder(group.key)))) }
      }
    }
    self.lines = lines
    let found = lines.enumerated().flatMap { index, line in line.places.map { ($0, index) } }
    places = found.map(\.0)
    positions = Dictionary(found) { first, _ in first }
  }

  func line(of place: RowPlace) -> Int? { positions[place] }

  /// The row so many places further on, or the first one.
  func moved(_ place: RowPlace?, by step: Int) -> RowPlace? {
    guard let place, let index = places.firstIndex(of: place) else { return places.first }
    return places[min(max(index + step, 0), places.count - 1)]
  }
}

/// Where rows dropped on the titles of a timeline would go. Its lines are all as high as each other, so a height is enough to know.
nonisolated enum TimelineInsertion {
  static func find(at y: CGFloat, head: CGFloat, line: CGFloat, in lines: [TimelineLine], arranges: Bool) -> (insertion: GridInsertion, y: CGFloat?)? {
    guard line > 0, !lines.isEmpty else { return nil }
    let index = min(max(Int((y - head) / line), 0), lines.count - 1)
    guard case .item(let id) = lines[index].id else { return nil }
    let top = head + CGFloat(index) * line
    guard let insertion = GridInsertion(on: GridLine(id: id, row: lines[index].row, group: lines[index].group), isLowerHalf: y > top + line / 2, arranges: arranges) else {
      return nil
    }
    return (insertion, insertion.line == nil ? nil : insertion.isBelow ? top + line : top)
  }
}
