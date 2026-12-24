import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// What a Folio archive says it is. The names are frozen: every file carries one.
enum ArchiveFormat: String, Sendable {
  /// A whole workspace.
  case backup = "com.shadow.apps.folio.backup"
  /// Some pages or templates.
  case pages = "com.shadow.apps.folio.pages"
}

/// The first thing read of an archive: what it holds, with the size and checksum of every other entry. A member this build does not know is ignored; one that
/// changes what the others mean raises `version`.
struct ArchiveManifest: Sendable, Equatable {
  static let fileName = "manifest.json"
  static let version = 1

  /// Records of one kind, in an entry of their own.
  struct Part: Sendable, Equatable {
    let name: String
    let kind: FolioKind
    let entries: Int
    let bytes: Int
    let digest: String
  }

  struct File: Sendable, Equatable {
    enum State: String, Sendable {
      case included
      /// On no device and in no storage that could be reached when the archive was made.
      case missing
      /// Left out on purpose, as an automatic backup does.
      case listed
    }

    let blob: BlobID
    let name: String
    let state: State
    var bytes: Int?
    var digest: String?
  }

  let format: ArchiveFormat
  let created: Int64
  let appVersion: String
  let registryVersion: Int
  let workspaceName: String
  let counts: BackupCounts
  /// Changes a newer version of the app made that this one could not read, and so could not write.
  let newerChanges: Int
  let parts: [Part]
  let files: [File]

  static func partName(_ number: Int) -> String {
    let text = String(number)
    return "records-" + String(repeating: "0", count: max(3 - text.count, 0)) + text + ".json"
  }

  static func fileName(of blob: BlobID) -> String { "files/\(blob)" }

  var includedFiles: [File] { files.filter { $0.state == .included } }
}

extension ArchiveManifest {
  func encoded() -> Data {
    CanonicalJSON.encode(
      .object([
        "format": .string(format.rawValue), "version": Self.version.stored, "created_at": created.stored, "app_version": .string(appVersion),
        "registry_version": registryVersion.stored, "workspace": .string(workspaceName), "counts": counts.stored, "newer_changes": newerChanges.stored,
        "records": .array(parts.map(\.stored)), "files": .array(files.map(\.stored)),
      ]))
  }

  /// A newer version is told apart before anything it may have changed is read.
  static func decoded(_ data: Data, as expected: ArchiveFormat) throws(FolioError) -> ArchiveManifest {
    let json: JSONValue
    do {
      json = try CanonicalJSON.decode(data, mode: .lenient)
    } catch {
      throw .damaged("\(fileName) does not decode: \(error.errorDescription ?? error.code)")
    }
    guard let name = json["format"]?.stringValue, let format = ArchiveFormat(rawValue: name) else { throw FolioError(.backupFormat, "The file was not made by Shadow Folio.") }
    guard format == expected else { throw FolioError(.backupOtherFormat, "The file is a \(format == .backup ? "backup of a workspace" : "file of pages").") }
    guard let version = json["version"].flatMap(Int.init(stored:)), version >= 1, let registry = json["registry_version"].flatMap(Int.init(stored:)), registry >= 1 else {
      throw .damaged("\(fileName) names no version")
    }
    guard version <= Self.version, registry <= FolioSchema.version else {
      throw FolioError(.backupNewer, "A newer version of the app made the file: \(version), records \(registry).")
    }
    guard let created = json["created_at"]?.intValue, let parts = json["records"]?.arrayValue?.compactMap(Part.init(stored:)), parts.count == json["records"]?.arrayValue?.count,
      let files = json["files"]?.arrayValue?.compactMap(File.init(stored:)), files.count == json["files"]?.arrayValue?.count
    else { throw .damaged("\(fileName) lacks something or names it wrongly") }
    guard Set(parts.map(\.name)).count == parts.count, Set(files.map(\.blob)).count == files.count else { throw .damaged("\(fileName) names an entry twice") }
    return ArchiveManifest(
      format: format, created: created, appVersion: json["app_version"]?.stringValue ?? "", registryVersion: registry, workspaceName: json["workspace"]?.stringValue ?? "",
      counts: BackupCounts(stored: json["counts"] ?? .null), newerChanges: min(max(json["newer_changes"].flatMap(Int.init(stored:)) ?? 0, 0), BackupCounts.maximum), parts: parts,
      files: files)
  }
}

extension ArchiveManifest.Part {
  fileprivate init?(stored: JSONValue) {
    guard let name = stored["name"]?.stringValue, ArchiveName.isSafePath(name), let kind = stored["kind"]?.stringValue.flatMap(FolioKind.init(rawValue:)),
      let entries = stored["entries"].flatMap(Int.init(stored:)), let bytes = stored["bytes"].flatMap(Int.init(stored:)), entries >= 0, bytes >= 0,
      let digest = stored["sha256"]?.stringValue
    else { return nil }
    self.init(name: name, kind: kind, entries: entries, bytes: bytes, digest: digest)
  }

  fileprivate var stored: JSONValue {
    .object(["name": .string(name), "kind": .string(kind.rawValue), "entries": entries.stored, "bytes": bytes.stored, "sha256": .string(digest)])
  }
}

extension ArchiveManifest.File {
  fileprivate init?(stored: JSONValue) {
    guard let blob = stored["blob"].flatMap(BlobID.init(stored:)), let state = stored["state"]?.stringValue.flatMap(State.init(rawValue:)) else { return nil }
    let bytes = stored["bytes"].flatMap(Int.init(stored:))
    let digest = stored["sha256"]?.stringValue
    if state == .included, bytes.map({ $0 >= 0 }) != true || digest == nil { return nil }
    self.init(blob: blob, name: stored["name"]?.stringValue ?? "", state: state, bytes: bytes, digest: digest)
  }

  fileprivate var stored: JSONValue {
    var members: [String: JSONValue] = ["blob": blob.stored, "state": .string(state.rawValue)]
    members["name"] = name.isEmpty ? nil : .string(name)
    members["bytes"] = bytes?.stored
    members["sha256"] = digest.map { .string($0) }
    return .object(members)
  }
}

/// One entry of records, in the shape of an `ArchivedKind`. It is written and read as canonical JSON, which takes a fraction of the time `Codable` does.
enum ArchiveRecords {
  static func encode(_ entry: ArchivedEntry) -> Data { CanonicalJSON.encode(.object(["key": .string(entry.key), "fields": .object(entry.fields ?? [:])])) }

  static func join(_ entries: [Data], of section: ArchivedKind) -> Data {
    var part = Data(#"{"entries":["#.utf8)
    part.reserveCapacity(entries.reduce(128) { $0 + $1.count + 1 })
    for (index, entry) in entries.enumerated() {
      if index > 0 { part.append(UInt8(ascii: ",")) }
      part.append(entry)
    }
    part.append(contentsOf: #"],"kind":"\#(section.kind)","shape":"\#(section.shape)","syncClass":"\#(section.syncClass)"}"#.utf8)
    return part
  }

  static func decode(_ data: Data) throws -> ArchivedKind {
    let json: JSONValue
    do {
      json = try CanonicalJSON.decode(data, mode: .lenient)
    } catch CanonicalJSONError.nestingTooDeep {
      // The part wraps a record more deeply than the store does, so a value the store just holds is past what canonical JSON reads.
      return try JSONDecoder().decode(ArchivedKind.self, from: data)
    }
    guard let kind = json["kind"]?.stringValue, let syncClass = json["syncClass"]?.stringValue, let shape = json["shape"]?.stringValue, let entries = json["entries"]?.arrayValue
    else { throw FolioError.damaged("a part of the records lacks its kind or its entries") }
    return ArchivedKind(
      kind: kind, syncClass: syncClass, shape: shape, entries: entries.map { ArchivedEntry(key: $0["key"]?.stringValue ?? "", fields: $0["fields"]?.objectValue) })
  }
}
