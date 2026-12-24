import Foundation
import ShadowCore

/// What the chosen files are, told by looking into them. This app's own files go to the backup's restorer; everything else goes to `Importer.plan`.
public enum ImportSource: Hashable, Sendable {
  /// A backup of a whole workspace, for `BackupRestorer`.
  case backup(URL)
  /// A file of pages or templates, for `BundleArchive`.
  case pages(URL)
  case files([URL])

  @concurrent
  public static func detect(_ urls: [URL]) async -> ImportSource {
    guard urls.count == 1, let url = urls.first, let format = format(of: url) else { return .files(urls) }
    return format == .backup ? .backup(url) : .pages(url)
  }

  static func format(of url: URL) -> ArchiveFormat? {
    let url = url.resolvingSymlinksInPath()
    guard FileCollector.isArchive(url, url.lastPathComponent), let archive = try? ZipArchive(contentsOf: url, maximumBytes: .max, maximumEntries: .max),
      let entry = archive.entries[ArchiveManifest.fileName], let data = try? archive.contents(of: entry, maximumBytes: 64 << 20)
    else { return nil }
    return (try? CanonicalJSON.decode(data, mode: .lenient))?["format"]?.stringValue.flatMap(ArchiveFormat.init(rawValue:))
  }
}
