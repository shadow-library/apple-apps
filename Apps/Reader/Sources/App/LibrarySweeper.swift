import Foundation
import OSLog
import ReaderCore
import ShadowCore
import ShadowStore

/// What a removal leaves on this device besides its record. A removed source takes its catalog mirror, update ledger and credential with it; a source the
/// library no longer names at all takes its mirror and ledger. A removed novel never loses its download here: a removal may arrive by sync, part way
/// through a remote change that restores it, and this device's copy may not be one any catalog can supply again. It stays, listed in Storage as no longer
/// in the library, until the owner removes it there; once nothing of it is on this device, its update ledger, reading appearance and cached cover go.
nonisolated struct LibrarySweeper: Sendable {
  static let log = Logger(subsystem: "com.shadow.apps.reader", category: "library")

  let stores: ReaderStores
  let mirror: CatalogMirror
  let updates: UpdateEngine
  let credentials: any CatalogCredentialStore
  let forgetNovel: @MainActor @Sendable (NovelID) -> Void

  struct Snapshot: Equatable, Sendable {
    var liveSources: Set<UUID> = []
    var removedSources: Set<UUID> = []
    var removedNovels: Set<NovelID> = []
  }

  /// What this run has already forgotten, so each removal is acted on once; a restored record leaves it, so a second removal counts.
  struct Memory: Equatable, Sendable {
    var liveSources: Set<UUID>?
    var sources: Set<UUID> = []
    var novels: Set<NovelID> = []
  }

  /// Sweeps after every change to the library's records or to what is on this device; returns when a store closes or the task is cancelled.
  func follow() async {
    let (marks, mark) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let stores = stores
    let watching = Task {
      await withTaskGroup { group in
        group.addTask { await Self.watch(stores.main, Self.snapshot, mark: mark) }
        group.addTask { await Self.watch(stores.content, ContentStorePresence.novels, mark: mark) }
      }
      mark.finish()
    }
    defer { watching.cancel() }
    var memory = Memory()
    for await _ in marks { await sweep(&memory) }
  }

  func sweep(_ memory: inout Memory) async {
    let snapshot: Snapshot
    let onDevice: Set<NovelID>
    do {
      snapshot = try await stores.main.read(Self.snapshot)
      onDevice = try await stores.content.read(ContentStorePresence.novels)
    } catch {
      Self.log.error("the library sweep could not read the library: \(Self.code(of: error), privacy: .public)")
      return
    }
    await act(on: snapshot, onDevice: onDevice, memory: &memory)
  }

  func act(on snapshot: Snapshot, onDevice: Set<NovelID>, memory: inout Memory) async {
    memory.sources.formIntersection(snapshot.removedSources)
    memory.novels.formIntersection(snapshot.removedNovels)
    if memory.liveSources != snapshot.liveSources {
      await forgetUnnamedSources()
      memory.liveSources = snapshot.liveSources
    }
    for source in snapshot.removedSources.subtracting(memory.sources) {
      await forget(source: source)
      memory.sources.insert(source)
    }
    for novel in snapshot.removedNovels.subtracting(onDevice).subtracting(memory.novels) {
      await forget(novel: novel)
      memory.novels.insert(novel)
    }
  }

  @Sendable
  static func snapshot(_ transaction: ReadTransaction) throws -> Snapshot {
    let sources = try SourceRecord.listing(in: transaction).entries
    let works = try WorkRecord.listing(in: transaction).entries
    let live = Set(works.filter { !$0.isRemoved }.map(\.record.novel))
    return Snapshot(
      liveSources: Set(sources.filter { !$0.isRemoved }.map(\.record.id)), removedSources: Set(sources.filter(\.isRemoved).map(\.record.id)),
      removedNovels: Set(works.filter { $0.isRemoved && !live.contains($0.record.novel) }.map(\.record.novel)))
  }

  @Sendable
  static func liveSources(_ transaction: ReadTransaction) throws -> Set<UUID> {
    Set(try SourceRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record.id))
  }

  private static func watch<Value: Equatable & Sendable>(
    _ store: VaultStore, _ read: @escaping @Sendable (ReadTransaction) throws -> Value, mark: AsyncStream<Void>.Continuation
  ) async {
    do {
      for try await _ in store.observeReads(read) { mark.yield() }
    } catch {
      log.error("the library sweep stopped: \(code(of: error), privacy: .public)")
    }
  }

  /// The live ids are read again here, not taken from the sweep's snapshot, so a source added since keeps the mirror its first refresh wrote.
  private func forgetUnnamedSources() async {
    let live: Set<UUID>
    do {
      live = try await stores.main.read(Self.liveSources)
    } catch {
      Self.log.error("the library sweep could not read the sources: \(Self.code(of: error), privacy: .public)")
      return
    }
    do throws(UpdateError) {
      try await updates.forgetSources(keeping: live)
    } catch {
      Self.log.error("forgetting unnamed sources' updates failed: \(error.code, privacy: .public)")
    }
    do throws(CatalogError) {
      try await mirror.forgetSources(keeping: live)
    } catch {
      Self.log.error("forgetting unnamed sources' mirrors failed: \(error.code, privacy: .public)")
    }
  }

  /// Keychain items cannot be listed, so a credential is found only through its removed record's id; each device removes its own.
  private func forget(source: UUID) async {
    do throws(UpdateError) {
      try await updates.forget(source: source)
    } catch {
      Self.log.error("forgetting a removed source's updates failed: \(error.code, privacy: .public)")
    }
    do throws(CatalogError) {
      try await mirror.forget(source: source)
      try credentials.remove(for: source)
    } catch {
      Self.log.error("forgetting a removed source's mirror or credential failed: \(error.code, privacy: .public)")
    }
  }

  private func forget(novel: NovelID) async {
    do throws(UpdateError) {
      try await updates.forget(novel: novel)
    } catch {
      Self.log.error("forgetting a removed novel's updates failed: \(error.code, privacy: .public)")
    }
    await forgetNovel(novel)
  }

  private static func code(of error: any Error) -> String {
    (error as? any ShadowError)?.code ?? "unknown"
  }
}
