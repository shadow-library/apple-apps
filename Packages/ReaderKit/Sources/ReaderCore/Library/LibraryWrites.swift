import Foundation
import ShadowCore
import ShadowStore

public struct LibraryWrites: Sendable {
  private let stores: ReaderStores
  private let clock: LibraryClock
  private let makeID: @Sendable () -> UUID

  public init(stores: ReaderStores, clock: @escaping LibraryClock, makeID: @escaping @Sendable () -> UUID = { UUID() }) {
    self.stores = stores
    self.clock = clock
    self.makeID = makeID
  }

  public func setStatus(_ status: LibraryStatus, of novel: NovelID) async throws(LibraryError) {
    let now = clock().epochMillis
    try await perform { transaction in
      try Self.requireWork(novel, in: transaction)
      try Self.applyStatus(status, of: novel, now: now, in: &transaction)
    }
  }

  public func setRating(_ rating: Int?, of novel: NovelID) async throws(LibraryError) {
    if let rating, !ReadingStatusRecord.ratings.contains(rating) { throw .invalidRating(rating) }
    let now = clock().epochMillis
    try await perform { transaction in
      try Self.requireWork(novel, in: transaction)
      try Self.ensureStatus(of: novel, now: now, in: &transaction)
      try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.rating = rating }
    }
  }

  public func follow(_ novel: NovelID, _ followed: Bool) async throws(LibraryError) {
    try await perform { transaction in
      try Self.requireWork(novel, in: transaction)
      try WorkRecord.edit(key: .work(novel), in: &transaction) { $0.followed = followed }
    }
  }

  @discardableResult
  public func createShelf(named name: String) async throws(LibraryError) -> UUID {
    let name = try Self.validName(name)
    let id = makeID()
    try await perform { transaction in
      let shelves = try Self.liveShelves(in: transaction)
      try ShelfRecord(id: id, name: name, order: (shelves.map(\.order).max() ?? -1) + 1).create(in: &transaction)
    }
    return id
  }

  public func renameShelf(_ id: UUID, to name: String) async throws(LibraryError) {
    let name = try Self.validName(name)
    try await perform { transaction in
      try Self.requireShelf(id, in: transaction)
      try ShelfRecord.edit(id: id, in: &transaction) { $0.name = name }
    }
  }

  public func reorderShelves(_ ids: [UUID]) async throws(LibraryError) {
    try await perform { transaction in
      let live = try Self.liveShelves(in: transaction)
      let known = Set(live.map(\.id))
      if let missing = ids.first(where: { !known.contains($0) }) { throw LibraryError.shelfNotFound(missing) }
      var seen = Set<UUID>()
      let requested = ids.filter { seen.insert($0).inserted }
      let rest = live.filter { !seen.contains($0.id) }.map(\.id)
      for (order, id) in (requested + rest).enumerated() { try ShelfRecord.edit(id: id, in: &transaction) { $0.order = order } }
    }
  }

  public func deleteShelf(_ id: UUID) async throws(LibraryError) {
    try await perform { transaction in
      try Self.requireShelf(id, in: transaction)
      for entry in try ReadingStatusRecord.listing(in: transaction).entries where entry.record.shelves.contains(id) {
        try ReadingStatusRecord.edit(key: entry.record.key, in: &transaction) { $0.shelves.removeAll { $0 == id } }
      }
      try ShelfRecord.remove(id: id, in: &transaction)
    }
  }

  public func add(_ novel: NovelID, toShelf shelf: UUID) async throws(LibraryError) {
    let now = clock().epochMillis
    try await perform { transaction in
      try Self.requireWork(novel, in: transaction)
      try Self.requireShelf(shelf, in: transaction)
      try Self.ensureStatus(of: novel, now: now, in: &transaction)
      try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { if !$0.shelves.contains(shelf) { $0.shelves.append(shelf) } }
    }
  }

  public func remove(_ novel: NovelID, fromShelf shelf: UUID) async throws(LibraryError) {
    try await perform { transaction in
      try Self.requireShelf(shelf, in: transaction)
      guard try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry != nil else { return }
      try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { $0.shelves.removeAll { $0 == shelf } }
    }
  }

  @discardableResult
  public func addBookmark(to novel: NovelID, at anchor: ReadingAnchor, note: String? = nil) async throws(LibraryError) -> UUID {
    let id = makeID()
    let now = clock().epochMillis
    return try await perform { transaction in
      try Self.requireWork(novel, in: transaction)
      let existing = try BookmarkRecord.listing(in: transaction).entries.lazy.filter { !$0.isRemoved }.map(\.record).first {
        $0.novel == novel && $0.chapter == anchor.chapter && $0.paragraphIndex == anchor.paragraphIndex && $0.paragraphHash == anchor.paragraphHash
      }
      if let existing {
        if let note, existing.note != note { try BookmarkRecord.edit(id: existing.id, in: &transaction) { $0.note = note } }
        return existing.id
      }
      try BookmarkRecord(
        id: id, novel: novel, chapter: anchor.chapter, paragraphIndex: anchor.paragraphIndex, paragraphHash: anchor.paragraphHash, note: note, createdAtMillis: now
      ).create(in: &transaction)
      return id
    }
  }

  public func setBookmarkNote(_ note: String?, of id: UUID) async throws(LibraryError) {
    try await perform { transaction in
      guard try Self.liveRecord(BookmarkRecord.read(id: id, in: transaction), ref: BookmarkRecord.ref(id)) != nil else { throw LibraryError.bookmarkNotFound(id) }
      try BookmarkRecord.edit(id: id, in: &transaction) { $0.note = note }
    }
  }

  public func removeBookmark(_ id: UUID) async throws(LibraryError) {
    try await perform { transaction in
      guard try Self.liveRecord(BookmarkRecord.read(id: id, in: transaction), ref: BookmarkRecord.ref(id)) != nil else { throw LibraryError.bookmarkNotFound(id) }
      try BookmarkRecord.remove(id: id, in: &transaction)
    }
  }

  public func removeFromLibrary(_ novel: NovelID) async throws(LibraryError) {
    try await perform { transaction in
      try Self.requireWork(novel, in: transaction)
      try WorkRecord.remove(ReaderKey.work(novel).ref, in: &transaction)
      for entry in try BookmarkRecord.listing(in: transaction).entries where !entry.isRemoved && entry.record.novel == novel {
        try BookmarkRecord.remove(id: entry.record.id, in: &transaction)
      }
    }
  }

  public func restoreToLibrary(_ novel: NovelID) async throws(LibraryError) {
    let now = clock().epochMillis
    try await perform { transaction in
      let ref = ReaderKey.work(novel).ref
      switch try WorkRecord.read(ref, in: transaction) {
      case .absent: throw LibraryError.notInLibrary(novel)
      case .unreadable(let reason): throw ReaderRecordError.unreadable(ref, reason)
      case .readable(let entry):
        guard entry.isRemoved else { return }
        try WorkRecord.restore(ref, in: &transaction)
      }
      for entry in try BookmarkRecord.listing(in: transaction).entries where entry.isRemoved && entry.record.novel == novel {
        try BookmarkRecord.restore(entry.record.ref, in: &transaction)
      }
      let status = try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry?.record.status.known
      guard status == nil || status == .finished || status == .dropped else { return }
      let hasProgress = try !ReadingProgressRecord.listing(of: novel, in: transaction).entries.isEmpty
      try Self.applyStatus(hasProgress ? .reading : .planned, of: novel, now: now, in: &transaction)
    }
  }

  @discardableResult
  public func addSource(named name: String, at url: SourceURL) async throws(LibraryError) -> UUID {
    let name = try Self.validName(name)
    let id = makeID()
    try await perform { transaction in
      if try Self.liveSources(in: transaction).contains(where: { $0.url == url }) { throw LibraryError.duplicateSource(url) }
      try SourceRecord(id: id, name: name, url: url).create(in: &transaction)
    }
    return id
  }

  public func renameSource(_ id: UUID, to name: String) async throws(LibraryError) {
    let name = try Self.validName(name)
    try await perform { transaction in
      try Self.requireSource(id, in: transaction)
      try SourceRecord.edit(id: id, in: &transaction) { $0.name = name }
    }
  }

  public func markSourceIndexed(_ id: UUID) async throws(LibraryError) {
    let now = clock().epochMillis
    try await perform { transaction in
      try Self.requireSource(id, in: transaction)
      try SourceRecord.edit(id: id, in: &transaction) { $0.indexedAtMillis = now }
    }
  }

  public func removeSource(_ id: UUID) async throws(LibraryError) {
    try await perform { transaction in
      try Self.requireSource(id, in: transaction)
      try SourceRecord.remove(id: id, in: &transaction)
    }
  }

  public func updateSettings(_ change: @escaping @Sendable (inout ReaderSettingsRecord) -> Void) async throws(LibraryError) {
    try await perform { transaction in try ReaderSettingsRecord.update(in: &transaction) { change(&$0) } }
  }

  static func applyStatus(_ status: LibraryStatus, of novel: NovelID, now: Int64, in transaction: inout WriteTransaction) throws {
    try ensureStatus(of: novel, now: now, in: &transaction)
    try ReadingStatusRecord.edit(key: .status(novel), in: &transaction) { record in
      let wasFinished = record.status == .known(.finished)
      record.status = .known(status)
      record.finishedAtMillis = status == .finished ? (wasFinished ? record.finishedAtMillis ?? now : now) : nil
    }
  }

  static func requireWork(_ novel: NovelID, in transaction: borrowing WriteTransaction) throws {
    guard try liveRecord(WorkRecord.read(key: .work(novel), in: transaction), ref: ReaderKey.work(novel).ref) != nil else { throw LibraryError.notInLibrary(novel) }
  }

  static func liveRecord<Record: ReaderRecord>(_ reading: ReaderReading<ReaderEntry<Record>>, ref: EntityRef) throws(ReaderRecordError) -> Record? {
    switch reading {
    case .absent: nil
    case .unreadable(let reason): throw .unreadable(ref, reason)
    case .readable(let entry): entry.isRemoved ? nil : entry.record
    }
  }

  @discardableResult
  private func perform<T: Sendable>(_ body: @escaping @Sendable (inout WriteTransaction) throws -> T) async throws(LibraryError) -> T {
    do {
      return try await stores.main.write(body)
    } catch {
      throw LibraryError(error)
    }
  }

  private static func ensureStatus(of novel: NovelID, now: Int64, in transaction: inout WriteTransaction) throws {
    guard try ReadingStatusRecord.read(key: .status(novel), in: transaction).entry == nil else { return }
    try ReadingStatusRecord(novel: novel, addedAtMillis: now).create(in: &transaction)
  }

  private static func requireShelf(_ id: UUID, in transaction: borrowing WriteTransaction) throws {
    guard try liveRecord(ShelfRecord.read(id: id, in: transaction), ref: ShelfRecord.ref(id)) != nil else { throw LibraryError.shelfNotFound(id) }
  }

  private static func requireSource(_ id: UUID, in transaction: borrowing WriteTransaction) throws {
    guard try liveRecord(SourceRecord.read(id: id, in: transaction), ref: SourceRecord.ref(id)) != nil else { throw LibraryError.sourceNotFound(id) }
  }

  private static func liveShelves(in transaction: borrowing WriteTransaction) throws -> [ShelfRecord] {
    try ShelfRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record).sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
  }

  private static func liveSources(in transaction: borrowing WriteTransaction) throws -> [SourceRecord] {
    try SourceRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.map(\.record)
  }

  private static func validName(_ name: String) throws(LibraryError) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw .invalidName }
    return trimmed
  }
}
