import Foundation

/// Saves a whole workspace to one file: every record as it is stored, removed ones and versions too, and every attachment a record names.
public struct BackupExporter: Sendable {
  public static let fileExtension = "foliobackup"
  /// The uniform type identifier of the files, which is also their format's name.
  public static let typeIdentifier = ArchiveFormat.backup.rawValue
  /// The largest file; a workspace with more attachments is refused before anything is written.
  public static let maximumBytes = ZipLimits.standard.bytes

  public enum Attachments: Sendable {
    case included
    /// Only their ids and sizes, for a backup that stays on a device whose workspace holds the files.
    case listed
  }

  private let workspace: FolioWorkspace
  private let appVersion: String
  private let limits: ZipLimits

  public init(_ workspace: FolioWorkspace, appVersion: String) {
    self.init(workspace, appVersion: appVersion, limits: .standard)
  }

  init(_ workspace: FolioWorkspace, appVersion: String, limits: ZipLimits) {
    self.workspace = workspace
    self.appVersion = appVersion
    self.limits = limits
  }

  /// A file name to offer, such as `Notes 2026-03-09.foliobackup`.
  public static func fileName(for workspaceName: String, on day: CivilDate) -> String {
    let title = workspaceName.isEmpty ? "Shadow Folio" : workspaceName
    return ArchiveName.stem(title, fallback: "Shadow Folio", bytes: ArchiveName.maximumBytes - 24) + " \(day).\(fileExtension)"
  }

  /// Writes the backup at `url`, whose folder must be one the app can write to, replacing a file that is there. An attachment that is not on this device is asked
  /// for from `source`; one that stays away is named in the result.
  @concurrent
  public func export(
    to url: URL, attachments: Attachments = .included, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> BackupResult {
    try await ArchiveJob(
      format: .backup, store: workspace.store, blobs: workspace.blobs, moment: workspace.moment(), appVersion: appVersion,
      state: attachments == .included ? .included : .listed, limits: limits
    ).write(to: url, source: source, progress)
  }
}
