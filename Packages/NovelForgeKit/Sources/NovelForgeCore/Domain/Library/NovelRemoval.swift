import Foundation
import GRDB
import ShadowCore
import ShadowJobs
import ShadowStore
import ShadowSync

/// Deletes a novel for good, on every device: each entity it owns is purged, so its id is dead and even a late edit from another device cannot bring it
/// back. A purge from another device never reaches this device's own writes, which it keeps sending, so `leftovers` finds those too. The AI ledger keeps
/// its calls, since they were paid for.
enum NovelRemoval {
  private static let kinds = NovelForgeKind.allCases.map(\.entityKind) + [JobSchema.jobKind, JobSchema.attemptKind]

  static func purge(_ novel: UUID, in transaction: inout WriteTransaction) throws(StoreError) {
    let owned = try leftovers(of: [novel], in: transaction)
    _ = try transaction.purge(NovelForgeKey.novel(novel))
    for ref in owned { _ = try transaction.purge(ref) }
    try ChatLocalCleanup.forget(novel: novel, in: transaction.database)
  }

  static func purgedNovels(in transaction: ReadTransaction) throws(StoreError) -> Set<UUID> {
    Set(try transaction.states(ofKind: NovelForgeKind.novel.entityKind, scope: .vault).compactMap { ref, state in isPurged(state) ? novelID(of: ref) : nil })
  }

  /// What still belongs to the novels beside their own records, and this device's own writes to anything already purged.
  static func leftovers<Reader: ScopedStateReader & ~Copyable>(of novels: Set<UUID>, in reader: borrowing Reader) throws(StoreError) -> [EntityRef] {
    var refs = [EntityRef]()
    var jobs = Set<EntityRef>()
    for kind in kinds {
      var purged = Set<EntityRef>()
      for (ref, state) in try reader.states(ofKind: kind, scope: .vault) {
        if isPurged(state) {
          purged.insert(ref)
        } else if kind != NovelForgeKind.novel.entityKind, belongs(ref, state, to: novels, jobs: jobs) {
          refs.append(ref)
          if kind == JobSchema.jobKind { jobs.insert(ref) }
        }
      }
      if kind == JobSchema.jobKind { jobs.formUnion(purged) }
      guard !purged.isEmpty else { continue }
      refs += try reader.states(ofKind: kind, scope: .own).compactMap { ref, state in purged.contains(ref) && !isPurged(state) ? ref : nil }
    }
    return refs
  }

  private static func belongs(_ ref: EntityRef, _ state: EntityState, to novels: Set<UUID>, jobs: Set<EntityRef>) -> Bool {
    switch ref.kind {
    case JobSchema.jobKind: JobRecords.reading(state, of: ref).record.flatMap { NovelJobAddress.novel(ofScope: $0.request.key.scope) }.map(novels.contains) ?? false
    case JobSchema.attemptKind: AttemptRecords.reading(state, of: ref).record.map { jobs.contains($0.start.job) } ?? false
    default: ProjectScope.novel(of: ref, state: state).map(novels.contains) ?? false
    }
  }

  private static func isPurged(_ state: EntityState) -> Bool {
    if case .purged = state { true } else { false }
  }
}

protocol ScopedStateReader: ~Copyable {
  func states(ofKind kind: EntityKind, scope: StateScope) throws(StoreError) -> [(ref: EntityRef, state: EntityState)]
}

extension ReadTransaction: ScopedStateReader {}

extension WriteTransaction: ScopedStateReader {}

extension VaultStore {
  /// Images are freed once nothing names them for this long, so one put just now, whose record is still to be written, stays.
  private static let blobGrace = Duration.seconds(3600)

  /// Deletes an archived novel with everything in it, on every device and for good. The caller stops what runs for it first (`JobEngine.stopWork(on:)`).
  public func deleteNovel(_ novel: UUID) async throws(DomainError) {
    try await writeDomain { transaction throws(DomainError) in
      guard case .live(let record) = try transaction.presence(NovelForgeKey.novel(novel), as: NovelRecord.self) else { throw .novelNotFound(novel) }
      guard record.archived else { throw .novelNotArchived(novel) }
      do throws(StoreError) {
        try NovelRemoval.purge(novel, in: &transaction)
      } catch {
        throw .store(error)
      }
    }
    await releaseImages()
  }

  /// Clears what arrived for novels already deleted, and what this device kept of those deleted elsewhere; false when there was nothing.
  @discardableResult
  public func sweepDeletedNovels() async throws(StoreError) -> Bool {
    let novels = try await read { transaction in try NovelRemoval.purgedNovels(in: transaction) }
    guard !novels.isEmpty else { return false }
    let leftovers = try await read { transaction in try NovelRemoval.leftovers(of: novels, in: transaction) }
    _ = try await write { transaction in
      for ref in leftovers { _ = try transaction.purge(ref) }
      for novel in novels { try ChatLocalCleanup.forget(novel: novel, in: transaction.database) }
    }
    await releaseImages()
    return !leftovers.isEmpty
  }

  private func releaseImages() async {
    guard let blobs = try? VaultBlobs(store: self, maximumBytes: NovelImages.maximumBytes) else { return }
    _ = try? await blobs.releaseUnnamed(olderThan: Self.blobGrace)
  }
}
