import Compression
import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// A snapshot ready to be named by a version record: its body is in the record already, or in a blob that was put for it.
struct PackedSnapshot: Sendable {
  let snapshot: PageSnapshot
  let digest: String
  let attachments: [BlobID]
  let body: VersionRecord.Body
  let blobBytes: Int?

  func record(_ id: VersionID, reason: VersionReason, name: String? = nil, at now: Int64) -> VersionRecord {
    VersionRecord(
      id: id, page: snapshot.blocks.page, createdAt: now, reason: reason, name: name, title: snapshot.title, digest: digest, blockCount: snapshot.blocks.count,
      attachments: attachments, body: body, blobBytes: blobBytes)
  }
}

/// Keeps a short body in the version's own record, where it syncs and reads with it, and a long one in a blob, so that listing versions never loads it.
struct SnapshotStorage: Sendable {
  static let inlineLimit = 48 * 1024

  let workspace: FolioWorkspace
  /// Brings a blob that is only in the cloud to this device.
  let fetch: (@Sendable (BlobID) async throws -> URL)?

  func pack(_ snapshot: PageSnapshot) async throws(FolioError) -> PackedSnapshot {
    let stored = snapshot.stored
    let json = CanonicalJSON.encode(stored)
    let attachments = snapshot.blobs
    let isInline = json.count <= Self.inlineLimit
    guard !isInline, let blobs = workspace.blobs else {
      let room = VaultStore.maximumChangeBytes - 64 * 1024 - attachments.count * 72 - snapshot.title.utf8.count * 6
      guard isInline || json.count <= room else { throw .versionTooLarge(bytes: json.count) }
      return PackedSnapshot(snapshot: snapshot, digest: snapshot.digest, attachments: attachments, body: .inline(stored), blobBytes: nil)
    }
    do throws(BlobError) {
      let blob = try await blobs.put(SnapshotCodec.pack(json))
      return PackedSnapshot(snapshot: snapshot, digest: snapshot.digest, attachments: attachments, body: .blob(blob), blobBytes: json.count)
    } catch {
      if case .tooLarge = error { throw .versionTooLarge(bytes: json.count) }
      throw .wrapping(error)
    }
  }

  func snapshot(of version: VersionRecord) async throws(FolioError) -> PageSnapshot {
    let snapshot = try PageSnapshot(stored: try await body(of: version), of: version.id, page: version.page)
    return try await workspace.read { reads in snapshot.renamed(try PageRecovery.ids(in: snapshot, reads)) }
  }

  private func body(of version: VersionRecord) async throws(FolioError) -> JSONValue {
    switch version.body {
    case .inline(let json): return json
    case .blob(let blob):
      let url = try await file(of: blob, for: version.id)
      do {
        guard let json = SnapshotCodec.unpack(try Data(contentsOf: url)) else { throw FolioError.versionUnreadable(version.id) }
        return try CanonicalJSON.decode(json, mode: .lenient)
      } catch {
        throw .versionUnreadable(version.id, cause: error)
      }
    }
  }

  private func file(of blob: BlobID, for version: VersionID) async throws(FolioError) -> URL {
    if let url = try await workspace.localURL(of: blob) { return url }
    guard let fetch else { throw .versionNotHere(version, blob) }
    do {
      return try await fetch(blob)
    } catch {
      throw .versionNotHere(version, blob, cause: error)
    }
  }
}

/// A snapshot's bytes in a blob: a one, the length of the JSON as eight bytes, and the JSON deflated; or the JSON itself when that is no longer.
enum SnapshotCodec {
  static let maximumBytes = 256 * 1024 * 1024
  private static let deflated: UInt8 = 1
  private static let headerBytes = 9

  static func pack(_ json: Data) -> Data {
    let source = [UInt8](json)
    var buffer = [UInt8](repeating: 0, count: source.count)
    let written = compression_encode_buffer(&buffer, buffer.count, source, source.count, nil, COMPRESSION_ZLIB)
    guard written > 0, written + headerBytes < source.count else { return json }
    var packed = Data([deflated])
    withUnsafeBytes(of: UInt64(source.count).bigEndian) { packed.append(contentsOf: $0) }
    packed.append(contentsOf: buffer[..<written])
    return packed
  }

  static func unpack(_ data: Data) -> Data? {
    guard data.first == deflated else { return data }
    let bytes = [UInt8](data)
    guard bytes.count > headerBytes else { return nil }
    let length = bytes[1..<headerBytes].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    guard length > 0, length <= UInt64(maximumBytes) else { return nil }
    let source = Array(bytes[headerBytes...])
    var buffer = [UInt8](repeating: 0, count: Int(length))
    guard compression_decode_buffer(&buffer, buffer.count, source, source.count, nil, COMPRESSION_ZLIB) == buffer.count else { return nil }
    return Data(buffer)
  }
}
