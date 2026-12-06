import Foundation
import ShadowStore
import Testing

@testable import ReaderCore

@Suite("ProgressRecorder", TestTimeLimit.standard)
struct ProgressRecorderTests {
  private typealias F = ReaderStoreFixture

  @Test func shouldKeepAPositionPendingUntilTheChapterHasBeenOpenLongEnough() throws {
    let fixture = try LibraryFixture()
    var tracker = ProgressTracker()
    tracker.observe(try fixture.position(1), at: 100)
    tracker.observe(try fixture.position(1, 600_000), at: 102)
    #expect(tracker.pending == nil)
    tracker.observe(try fixture.position(1, 700_000), at: 104)
    #expect(tracker.pending == (try fixture.position(1, 700_000)))
    tracker.observe(try fixture.position(2), at: 105)
    #expect(tracker.pending == (try fixture.position(1, 700_000)))
  }

  @Test func shouldHoldBackWritesInsideTheDebounceIntervalUntilFlushed() throws {
    let fixture = try LibraryFixture()
    var tracker = ProgressTracker(debounce: ProgressDebounce(minimumWriteInterval: 5))
    tracker.observe(try fixture.position(1), at: 0)
    tracker.observe(try fixture.position(1, 600_000), at: 4)
    #expect(tracker.isWriteDue(at: 4))
    #expect(tracker.take(at: 4) != nil)
    tracker.observe(try fixture.position(1, 700_000), at: 6)
    #expect(!tracker.isWriteDue(at: 6))
    #expect(tracker.isWriteDue(at: 9))
    #expect(tracker.take(at: nil) == (try fixture.position(1, 700_000)))
    #expect(tracker.pending == nil)
  }

  @Test func shouldWriteNothingBeforeDwellAndOnlyThisDevicesRowAfterIt() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    try await fixture.seedProgress(novel, on: fixture.otherDevice, chapter: 5, at: 1)
    let recorder = fixture.library().recorder(for: novel)
    #expect(try await recorder.record(position: try fixture.position(2), at: 0) == nil)
    #expect(try await recorder.record(position: try fixture.position(2, 600_000), at: 2) == nil)
    #expect(try await fixture.progressRows(novel).count == 1)
    #expect(try await recorder.record(position: try fixture.position(2, 700_000), at: 4) != nil)
    let rows = try await fixture.progressRows(novel)
    #expect(rows.count == 2)
    let mine = try #require(rows.first { $0.device == fixture.device.id })
    #expect(mine.position == (try fixture.position(2, 700_000)))
    #expect(mine.deviceName == fixture.device.name)
    #expect(mine.updatedAtMillis == fixture.clock.date.epochMillis)
    let other = try #require(rows.first { $0.device == fixture.otherDevice.id })
    #expect(other.updatedAtMillis == 1)
  }

  @Test func shouldNeverMoveFurthestBackwards() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let recorder = fixture.library().recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(5, 400_000), at: 0)
    _ = try await recorder.record(position: try fixture.position(5, 400_000), at: 5)
    _ = try await recorder.record(position: try fixture.position(2, 100_000), at: 6)
    _ = try await recorder.record(position: try fixture.position(2, 200_000), at: 12)
    try await recorder.flush()
    let mine = try #require(try await fixture.progressRows(novel).first)
    #expect(mine.position.chapter == (try F.chapter("c2")))
    #expect(mine.furthest == FurthestPosition(chapter: try F.chapter("c5"), fraction: try F.fraction(400_000)))
    _ = try await recorder.record(position: try fixture.position(5, 900_000), at: 20)
    _ = try await recorder.record(position: try fixture.position(5, 950_000), at: 30)
    try await recorder.flush()
    #expect(try await fixture.progressRows(novel).first?.furthest.fraction == (try F.fraction(950_000)))
  }

  @Test func shouldKeepThePendingPositionWhenAWriteFails() async throws {
    let fixture = try LibraryFixture()
    let novel = try F.novel("ghost")
    let recorder = fixture.library().recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(1), at: 0)
    await #expect(throws: LibraryError.self) { try await recorder.record(position: try fixture.position(1, 600_000), at: 4) }
    await #expect(throws: LibraryError.self) { try await recorder.flush() }
    await #expect(throws: LibraryError.self) { try await recorder.flush() }
  }

  @Test func shouldProposeFinishedAtTheEndOfACompletedNovelWithoutSettingIt() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", chapters: 3, status: .completed)
    let library = fixture.library()
    try await library.writes.setStatus(.reading, of: novel)
    let recorder = library.recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(3, 990_000), at: 0)
    let outcome = try await recorder.record(position: try fixture.position(3, 995_000), at: 5)
    #expect(outcome?.bookEnd == .finished)
    #expect(outcome?.markedFinished == false)
    #expect(try await fixture.status(novel)?.status == .known(.reading))
  }

  @Test func shouldMarkFinishedAtTheEndWhenAutoFinishIsOn() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", chapters: 3, status: .completed)
    let library = fixture.library(autoFinish: true)
    let recorder = library.recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(3, 990_000), at: 0)
    let outcome = try await recorder.record(position: try fixture.position(3, 995_000), at: 5)
    #expect(outcome?.markedFinished == true)
    let status = try await fixture.status(novel)
    #expect(status?.status == .known(.finished))
    #expect(status?.finishedAtMillis == fixture.clock.date.epochMillis)
  }

  @Test func shouldReportCaughtUpAtTheEndOfAnOngoingNovelAndNeverFinishIt() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", chapters: 3, status: .ongoing)
    let recorder = fixture.library(autoFinish: true).recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(3, 990_000), at: 0)
    let outcome = try await recorder.record(position: try fixture.position(3, 995_000), at: 5)
    #expect(outcome?.bookEnd == .caughtUp)
    #expect(outcome?.markedFinished == false)
    #expect(try await fixture.status(novel)?.status == .known(.reading))
  }

  @Test func shouldComparePositionsInTheSameChapterWhenNoChapterOrderIsAvailable() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt", installed: false)
    let recorder = fixture.library().recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(2, 500_000), at: 0)
    _ = try await recorder.record(position: try fixture.position(2, 600_000), at: 5)
    _ = try await recorder.record(position: try fixture.position(2, 100_000), at: 11)
    try await recorder.flush()
    let mine = try #require(try await fixture.progressRows(novel).first)
    #expect(mine.furthest.fraction == (try F.fraction(600_000)))
  }

  @Test func shouldMovePlannedToReadingOnTheFirstWriteButLeaveOtherStatusesAlone() async throws {
    let fixture = try LibraryFixture()
    let planned = try await fixture.seedWork("planned")
    let held = try await fixture.seedWork("held", chapters: 3, status: .completed)
    let library = fixture.library(autoFinish: true)
    try await library.writes.setStatus(.planned, of: planned)
    try await library.writes.setStatus(.onHold, of: held)
    for novel in [planned, held] {
      let recorder = library.recorder(for: novel)
      _ = try await recorder.record(position: try fixture.position(3, 990_000), at: 0)
      _ = try await recorder.record(position: try fixture.position(3, 995_000), at: 5)
    }
    #expect(try await fixture.status(planned)?.status == .known(.reading))
    let outcomeStatus = try await fixture.status(held)
    #expect(outcomeStatus?.status == .known(.onHold))
    #expect(outcomeStatus?.finishedAtMillis == nil)
  }

  @Test func shouldKeepTheNewestPositionWhenRecordAndFlushRunTogether() async throws {
    let fixture = try LibraryFixture()
    let novel = try await fixture.seedWork("salt")
    let recorder = fixture.library().recorder(for: novel)
    _ = try await recorder.record(position: try fixture.position(2), at: 0)
    for round in 0..<20 {
      let fraction = 100_000 + round * 10_000
      let position = try fixture.position(2, fraction)
      async let written = recorder.record(position: position, at: Double(10 + round * 10))
      async let flushed = recorder.flush()
      _ = try await (written, flushed)
      try await recorder.flush()
      #expect(try await fixture.progressRows(novel).first?.position == position)
    }
  }
}
