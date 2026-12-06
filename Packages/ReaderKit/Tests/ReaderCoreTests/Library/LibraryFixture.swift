import Foundation
import ShadowStore
import Synchronization

@testable import ReaderCore

final class TestContent: ContentPresence, ChapterOrdering {
  private let state = Mutex(State())
  private let signal = AsyncStream<Void>.makeStream()

  private struct State {
    var present = Set<NovelID>()
    var orders = [NovelID: [ChapterID]]()
    var failsPresence = false
    var failsOrdering = false
  }

  struct Unavailable: Error {}

  func novelsOnDevice() async throws -> Set<NovelID> {
    try state.withLock { state in
      if state.failsPresence { throw Unavailable() }
      return state.present
    }
  }

  func chapterIDs(for novel: NovelID) async throws -> [ChapterID]? {
    try state.withLock { state in
      if state.failsOrdering { throw Unavailable() }
      return state.orders[novel]
    }
  }

  func failPresence(_ fails: Bool) {
    state.withLock { $0.failsPresence = fails }
    signal.continuation.yield()
  }

  func failOrdering(_ fails: Bool) { state.withLock { $0.failsOrdering = fails } }

  func changes() -> AsyncStream<Void> { signal.stream }

  func install(_ novel: NovelID, chapters: [ChapterID]) {
    state.withLock {
      $0.present.insert(novel)
      $0.orders[novel] = chapters
    }
    signal.continuation.yield()
  }
}

final class TestClock: Sendable {
  private let now = Mutex(Date(timeIntervalSince1970: 1_765_000_000))

  var date: Date { now.withLock { $0 } }

  func advance(_ seconds: TimeInterval) { now.withLock { $0 = $0.addingTimeInterval(seconds) } }
}

struct LibraryFixture {
  typealias F = ReaderStoreFixture

  let stores: ReaderStores
  let content = TestContent()
  let clock = TestClock()
  let device = DeviceID(id: F.device, name: "Anna’s iPhone")
  let otherDevice = DeviceID(id: F.otherDevice, name: "Anna’s iPad")

  init() throws {
    stores = try ReaderStores.openInMemory()
  }

  func library(autoFinish: Bool = false, as device: DeviceID? = nil) -> ReaderLibrary {
    let clock = clock
    return ReaderLibrary(stores: stores, device: device ?? self.device, clock: { clock.date }, presence: content, ordering: content, autoFinish: autoFinish)
  }

  func chapters(_ count: Int) throws -> [ChapterID] { try (1...count).map { try F.chapter("c\($0)") } }

  @discardableResult
  func seedWork(_ id: String, title: String? = nil, chapters: Int = 10, status: PublicationStatus = .ongoing, followed: Bool = false, installed: Bool = true) async throws
    -> NovelID
  {
    let novel = try F.novel(id)
    let work = WorkRecord(novel: novel, title: title ?? id, publicationStatus: .known(status), chapterCount: chapters, followed: followed)
    _ = try await stores.main.write { transaction in try work.create(in: &transaction) }
    if installed { content.install(novel, chapters: try self.chapters(chapters)) }
    return novel
  }

  func seedProgress(_ novel: NovelID, on device: DeviceID, chapter: Int, fraction: Int = 500_000, furthest: Int? = nil, at millis: Int64) async throws {
    let position = ReadingPosition(chapter: try F.chapter("c\(chapter)"), fraction: try F.fraction(fraction), paragraphIndex: 0)
    let record = ReadingProgressRecord(
      novel: novel, device: device.id, position: position, furthest: FurthestPosition(chapter: try F.chapter("c\(furthest ?? chapter)"), fraction: try F.fraction(fraction)),
      updatedAtMillis: millis, deviceName: device.name)
    _ = try await stores.main.write { transaction in try record.save(in: &transaction) }
  }

  func position(_ chapter: Int, _ fraction: Int = 500_000) throws -> ReadingPosition {
    ReadingPosition(chapter: try F.chapter("c\(chapter)"), fraction: try F.fraction(fraction), paragraphIndex: 2)
  }

  func status(_ novel: NovelID) async throws -> ReadingStatusRecord? {
    try await stores.main.read { transaction in try ReadingStatusRecord.read(key: .status(novel), in: transaction) }.entry?.record
  }

  func progressRows(_ novel: NovelID) async throws -> [ReadingProgressRecord] {
    try await stores.main.read { transaction in try ReadingProgressRecord.listing(of: novel, in: transaction) }.entries.map(\.record)
  }
}
