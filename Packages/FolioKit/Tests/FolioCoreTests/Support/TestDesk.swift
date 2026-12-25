import Foundation
import ShadowCore
import ShadowStore
import Synchronization

@testable import FolioCore

/// One device's workspace, on disk so that it keeps attachments, with a clock and ids the test controls. Its directory goes when the desk does.
final class TestDesk: Sendable {
  static let start = CivilDate(year: 2026, month: 3, day: 9)?.date(minute: 9 * 60, in: .gmt) ?? .distantPast

  let workspace: FolioWorkspace
  let directory: URL
  private let clock: SharedTime

  init(seed: UInt64 = 1, start: Date = TestDesk.start, beforeWrite: @escaping @Sendable () -> Void = {}) throws {
    let time = SharedTime(start)
    directory = FileManager.default.temporaryDirectory.appending(path: "folio-\(UUID().uuidString)", directoryHint: .isDirectory)
    guard let vault = FolioVault(directory: directory) else { throw CocoaError(.fileNoSuchFile) }
    let ids = SharedIDs(seed: seed)
    workspace = FolioWorkspace(
      try FolioStore.open(vault, wallClock: { time.now }),
      clock: {
        beforeWrite()
        return time.now
      }, zone: { .gmt }, makeID: { ids.next() })
    clock = time
  }

  deinit { try? FileManager.default.removeItem(at: directory) }

  var now: Date { clock.now }
  func advance(by seconds: TimeInterval) { clock.advance(by: seconds) }

  /// Gives another desk what this one wrote and it has not seen, as a sync does.
  func send(to other: TestDesk) async throws {
    let lines = try await workspace.store.pendingChanges(limit: .max).map(\.line)
    _ = try await other.workspace.store.applyRemote(lines)
  }

  func exchange(with other: TestDesk) async throws {
    try await send(to: other)
    try await other.send(to: self)
  }

  @discardableResult
  func addPage(_ title: String, _ branches: [BlockBranch] = [], in container: PageContainer = .workspace, variant: PageVariant = .page) async throws -> PageID {
    try await workspace.write { moment, transaction in
      let id: PageID = moment.newID()
      let place = PagePlace(container, rank: .first)
      let page = PageRecord(id: id, variant: variant, createdAt: moment.millis, title: title, place: place)
      let content = PageContent(page, blocks: BlockTree(id, branches), database: variant == .database ? DatabaseContent() : nil)
      try BundleWriter.write(ContentBundle(roots: [id], pages: [id: content]), into: container, at: moment, in: &transaction)
      return id
    }
  }

  func blocks(of page: PageID) async throws -> BlockTree { try await workspace.read { try $0.blocks(of: page) } }

  /// Edits a page's blocks as the editor does: from what is stored now.
  func edit(_ page: PageID, _ change: @Sendable (inout BlockTree) -> Void) async throws {
    let base = try await blocks(of: page)
    var edited = base
    change(&edited)
    let after = edited
    try await workspace.write { moment, transaction in _ = try BlockWrites.commit(after, from: base, at: moment, in: &transaction) }
  }
}

final class SharedTime: Sendable {
  private let value: Mutex<Date>

  init(_ start: Date) { value = Mutex(start) }

  var now: Date { value.withLock { $0 } }
  func advance(by seconds: TimeInterval) { value.withLock { $0 += seconds } }
}

final class SharedIDs: Sendable {
  private let state: Mutex<(seed: UInt64, count: UInt64)>

  init(seed: UInt64) { state = Mutex((seed, 0)) }

  func next() -> UUID {
    let (seed, count) = state.withLock { state in
      state.count += 1
      return (state.seed, state.count)
    }
    return derivedID("test.folio.ids", "\(seed)|\(count)")
  }
}

enum Fixture {
  static func data(_ path: String) throws -> Data { try Data(contentsOf: url(path)) }

  static func url(_ path: String) -> URL {
    URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Fixtures/\(path)", directoryHint: .notDirectory).standardizedFileURL
  }
}
