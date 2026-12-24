import Foundation

/// Backups the app makes by itself in a folder on this device, which must lie outside the workspace's own. They hold every record but only list the attachments, so
/// each stays small; the files themselves are in the workspace for as long as it holds them.
public struct SafetyBackups: Sendable {
  public enum Reason: String, CaseIterable, Hashable, Sendable {
    case daily
    case restore
    case importing = "import"
    /// Before the workspace moves to another storage.
    case move
  }

  public enum State: Sendable, Equatable {
    case usable(BackupSummary)
    /// Cut short, changed or made by a newer version of the app, with the reason.
    case unusable(FolioError)
  }

  public struct Entry: Identifiable, Sendable, Equatable {
    /// The file's name.
    public let id: String
    public let url: URL
    public let created: Date
    public let reason: Reason
    public let bytes: Int
    public let state: State
  }

  /// How many daily backups are kept, before one for each of the weeks before them.
  public static let days = 7
  public static let weeks = 4
  /// How many are kept for each of the other reasons.
  public static let requested = 3

  private static let staleSeconds: TimeInterval = 24 * 60 * 60

  private let workspace: FolioWorkspace
  private let directory: URL
  private let appVersion: String

  public init(_ workspace: FolioWorkspace, in directory: URL, appVersion: String) {
    self.workspace = workspace
    self.directory = directory
    self.appVersion = appVersion
  }

  /// Makes today's backup when there is none yet, and lets go of those no longer kept. Nil when there was nothing to do; a workspace that never held anything is not
  /// worth a backup, and a day's backup that cannot be read counts as none.
  @concurrent
  @discardableResult
  public func makeDaily() async throws(FolioError) -> Entry? {
    let moment = workspace.moment()
    let isDone = try files().contains { $0.reason == .daily && CivilDate($0.created, in: moment.zone) == moment.today && Self.opens($0.url) }
    guard !isDone, try await !BackupRestorer(workspace).isEmpty() else { return nil }
    return try await make(.daily)
  }

  /// Makes a backup now, before something that changes a lot.
  @concurrent
  @discardableResult
  public func make(_ reason: Reason) async throws(FolioError) -> Entry {
    let moment = workspace.moment()
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      throw .file(error)
    }
    let file = SafetyFile(created: moment.millis, reason: reason, in: directory)
    let result = try await ArchiveJob(
      format: .backup, store: workspace.store, blobs: workspace.blobs, moment: moment, appVersion: appVersion, state: .listed
    ).write(to: file.url, source: nil, { _ in })
    thin(keeping: file, at: moment)
    return Entry(id: file.name, url: file.url, created: file.created, reason: reason, bytes: result.bytes, state: .usable(result.summary))
  }

  /// Every backup, newest first, each read through and checked. One that cannot be used is listed with why, and never stops the rest.
  @concurrent
  public func entries() async throws(FolioError) -> [Entry] {
    var entries = [Entry]()
    for file in try files() {
      let state: State
      do {
        state = .usable(try await BackupReader.inspect(file.url))
      } catch {
        if error.reason == .backupCancelled { throw error }
        state = .unusable(error)
      }
      entries.append(Entry(id: file.name, url: file.url, created: file.created, reason: file.reason, bytes: AttachmentFinder.size(file.url) ?? 0, state: state))
    }
    return entries
  }

  /// Puts a backup's pages into one new folder beside what the workspace holds now, sharing the attachments it still has.
  public func restoreAsCopy(
    _ entry: Entry, folder title: String, inside page: PageID? = nil, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> CopiedContent {
    try await BackupRestorer(workspace).restoreAsCopy(from: entry.url, folder: title, inside: page, source: source, progress: progress)
  }

  /// Makes another, empty workspace what the backup holds, taking the attachments from this one, or else from `source`.
  public func restoreExactly(
    _ entry: Entry, into other: FolioWorkspace, source: AttachmentSource? = nil, progress: @escaping BackupProgressHandler = { _ in }
  ) async throws(FolioError) -> RestoredBackup {
    let workspace = workspace
    return try await BackupRestorer(other).restoreExactly(
      from: entry.url,
      source: { blob in
        if let url = try await workspace.localURL(of: blob) { return url }
        return try await source?(blob)
      }, progress: progress)
  }

  public func delete(_ entry: Entry) throws(FolioError) {
    guard let file = try files().first(where: { $0.name == entry.id }) else { return }
    do {
      try FileManager.default.removeItem(at: file.url)
    } catch {
      throw .file(error)
    }
  }

  /// The files this type wrote, newest first; whatever else is in the folder is not its own.
  private func files() throws(FolioError) -> [SafetyFile] {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return [] }
    do {
      return try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).compactMap { SafetyFile($0, in: directory) }
        .sorted { ($0.created, $0.name) > ($1.created, $1.name) }
    } catch {
      throw .file(error)
    }
  }

  private static func opens(_ url: URL) -> Bool { (try? ArchiveReader(url, as: .backup)) != nil }

  /// A backup that was made is worth more than a tidy folder, so a file that cannot be removed is left for the next time.
  private func thin(keeping newest: SafetyFile, at moment: EditMoment) {
    guard let files = try? files() else { return }
    var kept: Set<String> = [newest.name]
    for reason in Reason.allCases where reason != .daily { kept.formUnion(files.filter { $0.reason == reason }.prefix(Self.requested).map(\.name)) }

    // A file dated after now was made while the clock was wrong; it must not push out those that tell the truth.
    let daily = files.filter { $0.reason == .daily }
    let usable = (daily.filter { $0.created <= moment.now } + daily.filter { $0.created > moment.now }).filter { Self.opens($0.url) }
    kept.formUnion(usable.prefix(Self.days).map(\.name))
    let week = moment.today.startOfWeek(firstWeekday: 1)
    for back in 1...Self.weeks {
      let start = week.adding(days: -7 * back)
      if let last = usable.first(where: { CivilDate($0.created, in: moment.zone).startOfWeek(firstWeekday: 1) == start }) { kept.insert(last.name) }
    }
    // One that cannot be read takes no place, and stays to be seen for as long as the weeks go back.
    let names = Set(usable.map(\.name))
    let first = week.adding(days: -7 * Self.weeks)
    kept.formUnion(daily.filter { !names.contains($0.name) && CivilDate($0.created, in: moment.zone) >= first }.map(\.name))
    for file in files where !kept.contains(file.name) { try? FileManager.default.removeItem(at: file.url) }
    removeStalePartials(before: moment.now.addingTimeInterval(-Self.staleSeconds))
  }

  /// What a stop in the middle of writing left behind.
  private func removeStalePartials(before limit: Date) {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
    for name in names where name.hasPrefix(ArchiveBuilder.partialPrefix) {
      let url = directory.appending(path: name, directoryHint: .notDirectory)
      guard let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, changed < limit else { continue }
      try? FileManager.default.removeItem(at: url)
    }
  }
}

/// A backup's name says when, in UTC, and why it was made, so that one whose content is damaged can still be listed: `folio-20260309-101500-123-daily.foliobackup`.
private struct SafetyFile {
  let name: String
  let url: URL
  let created: Date
  let reason: SafetyBackups.Reason

  init(created millis: Int64, reason: SafetyBackups.Reason, in directory: URL) {
    let created = Date(timeIntervalSince1970: Double(millis) / 1000)
    let day = CivilDate(created, in: .gmt)
    let rest = Int(millis - Int64(day.dayNumber) * 86_400_000)
    let clock = [rest / 3_600_000, rest / 60_000 % 60, rest / 1000 % 60].map { Self.padded($0, 2) }.joined()
    let date = day.description.filter { $0 != "-" }
    name = "folio-\(date)-\(clock)-\(Self.padded(rest % 1000, 3))-\(reason.rawValue).\(BackupExporter.fileExtension)"
    url = directory.appending(path: name, directoryHint: .notDirectory)
    self.created = created
    self.reason = reason
  }

  init?(_ name: String, in directory: URL) {
    guard let match = name.wholeMatch(of: /folio-(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)-(\d{3})-([a-z]+)\.foliobackup/) else { return nil }
    let parts = match.output
    guard let day = CivilDate("\(parts.1)-\(parts.2)-\(parts.3)"), let hour = Int(parts.4), let minute = Int(parts.5), let second = Int(parts.6), let millis = Int(parts.7),
      let reason = SafetyBackups.Reason(rawValue: String(parts.8))
    else { return nil }
    self.name = name
    url = directory.appending(path: name, directoryHint: .notDirectory)
    let time = ((hour * 60 + minute) * 60 + second) * 1000 + millis
    created = Date(timeIntervalSince1970: Double(Int64(day.dayNumber) * 86_400_000 + Int64(time)) / 1000)
    self.reason = reason
  }

  private static func padded(_ number: Int, _ width: Int) -> String {
    let text = String(number)
    return String(repeating: "0", count: max(width - text.count, 0)) + text
  }
}
