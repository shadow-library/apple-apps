import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public struct ProjectArchive: Sendable, Equatable {
  public let filename: String
  public let bytes: Data
  public let records: Int
  public let imageCount: Int
  public let missingImages: Int
}

extension VaultStore {
  public func exportProject(novel: UUID, appVersion: String, at date: Date = Date()) async throws(ProjectArchiveError) -> ProjectArchive {
    let schemas = NovelForgeKind.allCases.compactMap { registry[$0.entityKind] }
    let (info, kinds): (ProjectArchiveFile.Novel, [ArchivedKind])
    do {
      (info, kinds) = try await read { transaction in
        guard case .readable(let entry) = try NovelRecord.read(id: novel, in: transaction), !entry.isRemoved else { throw ProjectArchiveError.novelNotFound(novel) }
        let kinds = try EntityArchive.kinds(of: schemas, in: transaction) { ref, state in ProjectScope.novel(of: ref, state: state) == novel }
        return (ProjectArchiveFile.Novel(id: novel.uuidString.lowercased(), name: entry.record.name, title: entry.record.title), kinds)
      }
    } catch {
      if case .aborted(let cause) = error, let archive = cause as? ProjectArchiveError { throw archive }
      throw .store(error)
    }

    var entries = [ZipEntry]()
    var blobs = [ProjectArchiveFile.Blob]()
    var missing = 0
    let vault = try? VaultBlobs(store: self, maximumBytes: NovelImages.maximumBytes)
    for image in kinds.filter({ $0.kind == NovelForgeKind.image.rawValue }).flatMap(\.entries) {
      guard let fields = image.fields, fields[CommonField.removed.rawValue] != .bool(true), let name = fields[ImageField.blob.rawValue]?.stringValue,
        let id = BlobID(name)
      else { continue }
      let type = fields[ImageField.contentType.rawValue]?.stringValue ?? ""
      var file: String?
      if let vault, let url = try? await vault.localURL(of: id), let data = try? Data(contentsOf: url) {
        file = Self.blobPath(id, contentType: type)
        entries.append(ZipEntry(name: file ?? "", data: data))
      } else {
        missing += 1
      }
      let byteCount = fields[ImageField.byteCount.rawValue]?.intValue.flatMap { Int(exactly: $0) } ?? 0
      blobs.append(ProjectArchiveFile.Blob(id: id.description, contentType: type, byteCount: byteCount, file: file))
    }

    let file = ProjectArchiveFile(
      format: ProjectArchiveFile.format, version: ProjectArchiveFile.currentVersion, generatedAt: date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)),
      appVersion: appVersion, registryVersion: registry.version, novel: info, kinds: kinds, blobs: blobs)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    do {
      entries.insert(ZipEntry(name: ProjectArchiveFile.fileName, data: try encoder.encode(file)), at: 0)
      let id = "\(NovelPackage.slug(of: info.title ?? info.name).nilIfEmpty ?? "novel")-\(info.id)"
      return ProjectArchive(
        filename: "\(id).novelforge", bytes: try ZipWriter.write(entries), records: kinds.reduce(0) { $0 + $1.entries.count }, imageCount: blobs.count - missing,
        missingImages: missing)
    } catch let error as ExportError {
      throw .file(error.errorDescription ?? error.code)
    } catch {
      throw .file(error.localizedDescription)
    }
  }

  static func blobPath(_ id: BlobID, contentType: String) -> String {
    let ext = ImageContentType(rawValue: contentType)?.fileExtension
    return "\(ProjectArchiveFile.blobsFolder)/\(id.description)\(ext.map { ".\($0)" } ?? "")"
  }
}

extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
