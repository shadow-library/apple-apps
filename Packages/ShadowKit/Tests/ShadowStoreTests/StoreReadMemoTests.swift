import Foundation
import GRDB
import ShadowCore
import Synchronization
import Testing

@testable import ShadowStore

private let titles = ReadMemoKey("com.shadow.library.shadowstore.tests.titles")

private struct Rollback: Error {}

private final class Book: Sendable {}

private final class Computations: Sendable {
  private let count = Mutex(0)

  var value: Int { count.withLock { $0 } }

  func titles(in transaction: ReadTransaction) throws(StoreError) -> [String] {
    count.withLock { $0 += 1 }
    return try transaction.states(ofKind: Fixture.note, scope: .vault).compactMap { _, state in
      guard case .record(let record) = state else { return nil }
      return record.fields[ExactString("title")]?.value.stringValue
    }
  }
}

private func note(_ index: Int) -> EntityRef {
  EntityRef(kind: Fixture.note, key: Fixture.key("k\(index)"))
}

@Suite("VaultStore read memos", TestTimeLimit.standard)
struct StoreReadMemoTests {
  @Test("should compute once for every read of the same committed state")
  func shouldShareAValueBetweenReadsOfOneState() async throws {
    let store = try StoreFixture.open()
    _ = try await store.write { transaction in try transaction.set(note(1), ["title": "a"]) }
    let computations = Computations()
    for _ in 0..<3 {
      let read = try await store.read { transaction in try transaction.memoized(titles) { () throws(StoreError) in try computations.titles(in: transaction) } }
      #expect(read == ["a"])
    }
    #expect(computations.value == 1)
  }

  @Test("should compute again after a local write, a remote apply and a commit outside the kernel")
  func shouldComputeAgainAfterEveryCommit() async throws {
    let store = try StoreFixture.open()
    let computations = Computations()
    let memoized = { @Sendable () async throws -> [String] in
      try await store.read { transaction in try transaction.memoized(titles) { () throws(StoreError) in try computations.titles(in: transaction) } }
    }
    #expect(try await memoized() == [])
    _ = try await store.write { transaction in try transaction.set(note(1), ["title": "a"]) }
    #expect(try await memoized() == ["a"])
    let change = Fixture.change(.set, Fixture.note, Fixture.key("k2"), clock: Fixture.clock(1, replica: 1), fields: ["title": "b"])
    _ = try await store.applyRemote([change.canonicalBytes()])
    #expect(try await memoized().sorted() == ["a", "b"])
    try await store.writing { db in try db.execute(sql: "CREATE TABLE IF NOT EXISTS memo_local (id INTEGER PRIMARY KEY)") }
    _ = try await memoized()
    #expect(computations.value == 4)
  }

  @Test("should release a state's values once a commit moves past it")
  func shouldReleaseValuesAtTheNextCommit() async throws {
    let store = try StoreFixture.open()
    weak var released: Book?
    do {
      let book = try await store.read { transaction in transaction.memoized(titles) { Book() } }
      released = book
    }
    #expect(released != nil)
    _ = try await store.write { transaction in try transaction.set(note(1), ["title": "a"]) }
    #expect(released == nil)
  }

  @Test("should keep the memo across a rolled back write")
  func shouldKeepTheMemoAcrossARollback() async throws {
    let store = try StoreFixture.open()
    let computations = Computations()
    let memoized = { @Sendable () async throws -> [String] in
      try await store.read { transaction in try transaction.memoized(titles) { () throws(StoreError) in try computations.titles(in: transaction) } }
    }
    #expect(try await memoized() == [])
    await #expect(throws: (any Error).self) {
      _ = try await store.write { transaction in
        _ = try transaction.set(note(1), ["title": "a"])
        throw Rollback()
      }
    }
    #expect(try await memoized() == [])
    #expect(computations.value == 1)
  }

  @Test("should never memoize in a transaction built outside a store read")
  func shouldNotMemoizeAHandBuiltTransaction() async throws {
    let store = try StoreFixture.open()
    let computations = Computations()
    let registry = store.registry
    for _ in 0..<2 {
      _ = try await store.reading { db in
        let transaction = ReadTransaction(database: db, registry: registry)
        return try transaction.memoized(titles) { () throws(StoreError) in try computations.titles(in: transaction) }
      }
    }
    #expect(computations.value == 2)
  }

  @Test("should serve observers the value they would compute while writes land beside their reads")
  func shouldNeverServeAnotherStatesValue() async throws {
    let directory = TemporaryDirectory()
    let store = try StoreFixture.open(at: .file(directory.storeURL))
    let computations = Computations()
    let writes = Task {
      for index in 0..<150 { _ = try await store.write { transaction in try transaction.set(note(index % 7), ["title": .string("t\(index)")]) } }
    }
    try await withThrowingTaskGroup(of: Void.self) { group in
      for _ in 0..<4 {
        group.addTask {
          for _ in 0..<150 {
            let (memoized, fresh) = try await store.read { transaction in
              let memoized = try transaction.memoized(titles) { () throws(StoreError) in try computations.titles(in: transaction) }
              return (memoized, try computations.titles(in: transaction))
            }
            #expect(memoized == fresh)
          }
        }
      }
      try await group.waitForAll()
    }
    try await writes.value
  }
}
