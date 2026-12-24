import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// When, where and on which device an edit happens, taken once for each write so that everything in it agrees.
public struct EditMoment: Sendable {
  public let now: Date
  public let zone: TimeZone
  /// Names this device in a text's version.
  public let device: String
  private let makeID: @Sendable () -> UUID

  public init(now: Date, zone: TimeZone, device: String, makeID: @escaping @Sendable () -> UUID = { UUID.v7() }) {
    self.now = now
    self.zone = zone
    self.device = device
    self.makeID = makeID
  }

  public var millis: Int64 { Int64((now.timeIntervalSince1970 * 1000).rounded(.down)) }
  public var today: CivilDate { CivilDate(now, in: zone) }
  /// Minutes since midnight.
  public var minute: Int {
    let start = today.date(in: zone)
    return min(max(Int(now.timeIntervalSince(start) / 60), 0), 24 * 60 - 1)
  }

  public func newID<Scope>() -> FolioID<Scope> { FolioID(makeID()) }
}

/// An open workspace: every area reads, writes and observes through this one value.
public struct FolioWorkspace: Sendable {
  public let store: VaultStore
  /// Nil for a workspace in memory, which keeps no attachments.
  public let blobs: VaultBlobs?
  private let clock: @Sendable () -> Date
  private let zone: @Sendable () -> TimeZone
  private let makeID: @Sendable () -> UUID

  public init(
    _ store: VaultStore, clock: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current },
    makeID: @escaping @Sendable () -> UUID = { UUID.v7() }
  ) {
    self.store = store
    self.clock = clock
    self.zone = zone
    self.makeID = makeID
    blobs = store.blobDirectory == nil ? nil : try? VaultBlobs(store: store)
  }

  public func moment() -> EditMoment { EditMoment(now: clock(), zone: zone(), device: String(store.replica.description.suffix(12)), makeID: makeID) }

  @discardableResult
  public func write<Value: Sendable>(_ body: @Sendable (EditMoment, inout WriteTransaction) throws -> Value) async throws(FolioError) -> Value {
    let moment = moment()
    do throws(StoreError) {
      return try await store.write { transaction in try body(moment, &transaction) }
    } catch {
      throw .wrapping(error)
    }
  }

  public func read<Value: Sendable>(_ body: @Sendable (IndexReads) throws -> Value) async throws(FolioError) -> Value {
    do throws(StoreError) {
      return try await store.read { transaction in try body(IndexReads(transaction)) }
    } catch {
      throw .wrapping(error)
    }
  }

  /// Reads now and again after every commit that touches one of the kinds, on any device, and passes on what differs.
  public func observe<Value: Sendable & Equatable>(_ kinds: Set<FolioKind>, _ read: @escaping @Sendable (IndexReads) throws -> Value) -> AsyncThrowingStream<Value, any Error> {
    store.observeReads(writingTo: Set(kinds.map(IndexTable.name(of:)))) { transaction in try read(IndexReads(transaction)) }
  }

  /// Keeps a file's bytes. Name the blob in a record afterwards; one that nothing names is let go.
  public func addFile(_ data: Data, name: String, type: String, size: (width: Int, height: Int)? = nil) async throws(FolioError) -> FileReference {
    let blobs = try attachments()
    do throws(BlobError) {
      return FileReference(blob: try await blobs.put(data), name: name, type: type, bytes: data.count, width: size?.width, height: size?.height)
    } catch {
      throw .wrapping(error)
    }
  }

  public func addFile(contentsOf url: URL, name: String, type: String, size: (width: Int, height: Int)? = nil) async throws(FolioError) -> FileReference {
    let blobs = try attachments()
    let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    do throws(BlobError) {
      return FileReference(blob: try await blobs.put(contentsOf: url), name: name, type: type, bytes: bytes, width: size?.width, height: size?.height)
    } catch {
      throw .wrapping(error)
    }
  }

  /// The file on this device; nil while it is still in the cloud.
  public func localURL(of blob: BlobID) async throws(FolioError) -> URL? {
    guard let blobs else { return nil }
    do throws(BlobError) {
      return try await blobs.localURL(of: blob)
    } catch {
      throw .wrapping(error)
    }
  }

  func attachments() throws(FolioError) -> VaultBlobs {
    guard let blobs else { throw FolioError(.blob, "A workspace in memory keeps no attachments.") }
    return blobs
  }
}
