import ShadowCore
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("VersionThinning", TestTimeLimit.standard)
struct VersionThinningTests {
  private static let now: Int64 = 1_772_000_000_000
  private static let (hour, day) = (VersionThinning.hour, VersionThinning.day)

  private static func items(_ ages: [Int64], isKept: Bool = false) -> [VersionThinning.Item] { ages.map { VersionThinning.Item(id: .new(), createdAt: now - $0, isKept: isKept) } }
  private static func left(_ items: [VersionThinning.Item], at now: Int64 = now) -> [VersionThinning.Item] {
    let surplus = Set(VersionThinning.surplus(items, now: now))
    return items.filter { !surplus.contains($0.id) }
  }

  @Test func shouldKeepEverythingOfTheLastDay() {
    let items = Self.items((0..<90).map { $0 * 15 * 60_000 })
    #expect(Self.left(items).count == 90)
  }

  @Test func shouldKeepTheNewestOfEachDayAndThenOfEachWeek() {
    let items = Self.items((0..<(200 * 4)).map { $0 * 6 * Self.hour })
    let left = Self.left(items)
    let old = left.filter { Self.now - $0.createdAt >= 30 * Self.day }
    let middle = left.filter { Self.now - $0.createdAt >= Self.day && Self.now - $0.createdAt < 30 * Self.day }
    let days = Set(middle.map { $0.createdAt / Self.day })
    #expect(left.count - old.count - middle.count == 4)
    #expect(days.count == middle.count && (29...30).contains(middle.count))
    #expect((24...26).contains(old.count))
    // The newest of them can be close to the next, where the days end in the middle of a week.
    for (newer, older) in zip(old.dropFirst(), old.dropFirst(2)) { #expect((6...8).contains((newer.createdAt - older.createdAt) / Self.day)) }
  }

  @Test func shouldNeverThinWhatIsKeptNorCountItAsTheNewest() {
    let named = Self.items([40 * Self.day], isKept: true)
    let older = Self.items([40 * Self.day + Self.hour])
    #expect(Self.left(named + older).count == 2)
  }

  @Test func shouldCapWhatAPageKeeps() {
    let recent = Self.items((0..<200).map { $0 * 7 * 60_000 })
    let weekly = Self.items((0..<60).map { 40 * Self.day + $0 * 7 * Self.day })
    let left = Self.left(recent + weekly)
    #expect(left.count <= VersionThinning.limit)
    #expect(left.count { Self.now - $0.createdAt > 40 * Self.day - 1 } == 60, "a crowded day does not cost the weeks before it")
    #expect(left.contains { $0.id == recent[0].id })
    let named = Self.items((0..<500).map { $0 * Self.hour }, isKept: true)
    #expect(Self.left(named + weekly).count == 520, "named versions leave room for some others")
  }

  @Test func shouldTakeNothingMoreWhenRunAgain() throws {
    try forAll { (generator: inout SeededGenerator) in
      let items = Self.random(using: &generator)
      let left = Self.left(items)
      #expect(VersionThinning.surplus(left, now: Self.now).isEmpty)
    }
  }

  /// Each device has seen some of the versions and thins at its own time; then they sync.
  @Test func shouldLeaveSomethingOfEveryWeekWhateverTwoDevicesThin() throws {
    try forAll { (generator: inout SeededGenerator) in
      let items = Self.random(using: &generator).filter { !$0.isKept }
      let mine = items.filter { _ in Int.random(in: 0..<4, using: &generator) > 0 }
      let theirs = items.filter { _ in Int.random(in: 0..<4, using: &generator) > 0 }
      let later = Self.now + Int64.random(in: 0..<(3 * Self.day), using: &generator)
      let gone = Set(VersionThinning.surplus(mine, now: Self.now)).union(VersionThinning.surplus(theirs, now: later))
      let left = items.filter { !gone.contains($0.id) }
      func weeks(_ items: [VersionThinning.Item]) -> Set<Int64> { Set(items.map { ($0.createdAt / Self.day + 3) / 7 }) }
      #expect(weeks(left).count >= min(weeks(items).count, VersionThinning.least) / 2)
      #expect(left.isEmpty == items.isEmpty)
      let newest = items.max { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }?.id
      #expect(newest.map { !gone.contains($0) } ?? true)
    }
  }

  private static func random(using generator: inout SeededGenerator) -> [VersionThinning.Item] {
    (0..<Int.random(in: 0...150, using: &generator)).map { _ in
      let span = [day, 5 * day, 60 * day, 700 * day].randomElement(using: &generator) ?? day
      return VersionThinning.Item(id: .new(), createdAt: now - Int64.random(in: 0..<span, using: &generator), isKept: Int.random(in: 0..<10, using: &generator) == 0)
    }
  }

  @Test func shouldThinPagesInTheWorkspace() async throws {
    let desk = try TestDesk()
    let writes = VersionWrites(desk.workspace)
    let (page, quiet) = (try await desk.addPage("Busy", [BlockBranch(Block(.paragraph, "0"))]), try await desk.addPage("Quiet"))
    try await writes.snapshotIfNeeded(quiet)
    let start = desk.workspace.moment().millis
    try await desk.workspace.write { [page] moment, transaction in
      func add(_ hours: Int64, _ reason: VersionReason, _ name: String? = nil) throws {
        try VersionRecord(
          id: moment.newID(), page: page, createdAt: start + hours * VersionThinning.hour, reason: reason, name: name, title: "Busy", digest: "\(hours)", blockCount: 0,
          attachments: [], body: .inline(["format": 1])
        ).create(in: &transaction)
      }
      for hours in stride(from: Int64(0), to: 48, by: 2) { try add(hours, .automatic) }
      try add(1, .named, "Kept")
      try add(3, .beforeRestore)
    }
    desk.advance(by: 10 * 86_400)
    #expect(try await writes.thin() == 21)
    let left = try await desk.workspace.versions(of: page)
    #expect(left.map { ($0.createdAt - start) / VersionThinning.hour } == [46, 38, 14, 3, 1])
    #expect(try await writes.thin() == 0)
    desk.advance(by: 30 * 86_400)
    try await writes.thin()
    #expect(try await desk.workspace.versions(of: page).map { ($0.createdAt - start) / VersionThinning.hour } == [46, 1])
    #expect(try await desk.workspace.versions(of: quiet).count == 1)
  }
}
