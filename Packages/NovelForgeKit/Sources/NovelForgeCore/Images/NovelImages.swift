import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum ImageSlot: Sendable, Equatable {
  case cover
  case entity(String)
  case scene(chapter: Int)
}

public struct NovelImage: Sendable, Equatable {
  public let record: ImageRecord
  public let localURL: URL?

  public var role: ImageRole? {
    guard case .known(let role) = record.role else { return nil }
    return role
  }
}

/// A novel's cover, scene images and the pictures of its story bible entries: each one a blob of the main store and an `nf_image` record naming it.
public struct NovelImages: Sendable {
  public static let maximumBytes = 16 * 1024 * 1024

  public let store: VaultStore
  private let blobs: VaultBlobs

  public init(store: VaultStore) throws(ImageError) {
    self.store = store
    do {
      blobs = try VaultBlobs(store: store, maximumBytes: Self.maximumBytes)
    } catch {
      throw .blob(error)
    }
  }

  @discardableResult
  public func put(_ data: Data, in slot: ImageSlot, of novel: UUID, caption: String? = nil) async throws(ImageError) -> ImageRecord {
    try await put(data, in: slot, of: novel, caption: caption, key: UUID().uuidString.lowercased())
  }

  @discardableResult
  func put(_ data: Data, in slot: ImageSlot, of novel: UUID, caption: String?, key: String) async throws(ImageError) -> ImageRecord {
    guard let type = ImageContentType(sniffing: data) else { throw .unsupportedFormat }
    guard data.count <= Self.maximumBytes else { throw .tooLarge(bytes: data.count, limit: Self.maximumBytes) }
    try await check(slot, of: novel)
    let id: BlobID
    do {
      id = try await blobs.put(data)
    } catch {
      throw .blob(error)
    }
    do {
      return try await store.write { transaction in try Self.write(id, type: type, byteCount: data.count, slot: slot, novel: novel, key: key, caption: caption, in: &transaction) }
    } catch {
      throw .store(error)
    }
  }

  public func setCaption(_ caption: String?, of image: ImageRecord) async throws(ImageError) {
    var edit = ImageEdit()
    edit.caption = .set(caption)
    do {
      try await store.write { [edit] transaction in _ = try ImageRecord.edit(novel: image.key.novel, image: image.image, edit, in: &transaction) }
    } catch {
      throw .store(error)
    }
  }

  public func remove(_ image: ImageRecord) async throws(ImageError) {
    do {
      try await store.write { transaction in _ = try ImageRecord.remove(novel: image.key.novel, image: image.image, in: &transaction) }
    } catch {
      throw .store(error)
    }
  }

  public func images(of novel: UUID) async throws(ImageError) -> [NovelImage] {
    let listing: RecordListing<ImageRecord>
    do {
      listing = try await store.read { transaction in try ImageRecord.listing(novel: novel, in: transaction) }
    } catch {
      throw .store(error)
    }
    var images = [NovelImage]()
    for entry in listing.entries where !entry.isRemoved {
      images.append(NovelImage(record: entry.record, localURL: await localURL(of: entry.record)))
    }
    return images.sorted(by: Self.isBefore)
  }

  public func localURL(of record: ImageRecord) async -> URL? {
    guard let id = BlobID(record.blob) else { return nil }
    return try? await blobs.localURL(of: id)
  }

  private func check(_ slot: ImageSlot, of novel: UUID) async throws(ImageError) {
    do {
      try await store.read { transaction in
        guard case .readable(let entry) = try NovelRecord.read(id: novel, in: transaction), !entry.isRemoved else { throw ImageError.novelNotFound(novel) }
        switch slot {
        case .cover: break
        case .entity(let entity): _ = try Self.role(of: entity, novel: novel, in: transaction)
        case .scene(let chapter):
          guard chapter >= 1 else { throw ImageError.chapterOutOfRange(chapter) }
        }
      }
    } catch {
      if case .aborted(let cause) = error, let image = cause as? ImageError { throw image }
      throw .store(error)
    }
  }

  private static func write(
    _ id: BlobID, type: ImageContentType, byteCount: Int, slot: ImageSlot, novel: UUID, key: String, caption: String?, in transaction: inout WriteTransaction
  ) throws -> ImageRecord {
    let record: ImageRecord
    switch slot {
    case .cover:
      record = ImageRecord(
        novel: novel, image: ImageRecord.coverKey, role: .known(.cover), blob: id.description, contentType: type.rawValue, byteCount: byteCount, caption: caption)
    case .entity(let entity):
      let position = try nextPosition(in: novel, transaction: transaction) { $0.isPicture(of: entity) }
      record = ImageRecord(
        novel: novel, image: key, role: .known(try role(of: entity, novel: novel, in: transaction)), entity: entity, blob: id.description, contentType: type.rawValue,
        byteCount: byteCount, caption: caption, position: position)
    case .scene(let chapter):
      let position = try nextPosition(in: novel, transaction: transaction) { $0.role == .known(.scene) && $0.chapter == chapter }
      record = ImageRecord(
        novel: novel, image: key, role: .known(.scene), chapter: chapter, blob: id.description, contentType: type.rawValue,
        byteCount: byteCount, caption: caption, position: position)
    }
    _ = try record.create(in: &transaction)
    return record
  }

  private static func role<Transaction: StateReading & ~Copyable>(of entity: String, novel: UUID, in transaction: borrowing Transaction) throws -> ImageRole {
    guard case .readable(let found) = try EntityRecord.read(novel: novel, entity: entity, in: transaction), !found.isRemoved else { throw ImageError.entityNotFound(entity) }
    return found.record.type == .known(.character) ? .character : .reference
  }

  private static func nextPosition(in novel: UUID, transaction: borrowing WriteTransaction, where matches: (ImageRecord) -> Bool) throws -> Int {
    let listing = try ImageRecord.listing(novel: novel, in: transaction)
    return (listing.entries.filter { !$0.isRemoved && matches($0.record) }.map(\.record.position).max() ?? -1) + 1
  }

  private static func isBefore(_ left: NovelImage, _ right: NovelImage) -> Bool {
    let (one, other) = (left.record, right.record)
    return (rank(one), one.entity ?? "", one.chapter ?? 0, one.position, one.image) < (rank(other), other.entity ?? "", other.chapter ?? 0, other.position, other.image)
  }

  private static func rank(_ record: ImageRecord) -> Int {
    switch record.role {
    case .known(.cover): 0
    case .known(.character): 1
    case .known(.reference): 2
    case .known(.scene): 3
    case .unknown: 4
    }
  }
}
