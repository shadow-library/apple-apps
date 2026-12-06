import Foundation
import ShadowStore

/// `project.json` of a project archive. Every record of the novel is kept as the store holds it, grouped by kind, so a kind or field a later build adds is carried
/// without this file changing shape: `version` rises only when the file's own structure changes, `registryVersion` says which schema the records were written under.
/// A reader ignores members it does not know.
public struct ProjectArchiveFile: Codable, Equatable, Sendable {
  public static let format = "com.shadow.apps.novelforge.project"
  public static let currentVersion = 1
  public static let fileName = "project.json"
  public static let blobsFolder = "blobs"

  public struct Novel: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let title: String?
  }

  /// `file` is the blob's path in the archive, or nil when the exporting device did not hold it.
  public struct Blob: Codable, Equatable, Sendable {
    public let id: String
    public let contentType: String
    public let byteCount: Int
    public let file: String?
  }

  public let format: String
  public let version: Int
  public let generatedAt: String
  public let appVersion: String
  public let registryVersion: Int
  public let novel: Novel
  public let kinds: [ArchivedKind]
  public let blobs: [Blob]
}
