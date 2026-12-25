import Foundation
import GRDB
import ShadowCore
import ShadowStore
import ShadowSync

/// One thing done to keep a workspace in order. A step says how many things it did and nothing about them, since that is what diagnostics may hold.
public struct UpkeepStep: Sendable {
  public struct Name: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) {
      self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
      rawValue = value
    }
  }

  public enum Pace: Hashable, Sendable {
    case eachTime
    /// At most once an hour, and again when a day has begun since.
    case hourly
    case daily
  }

  public let name: Name
  public let pace: Pace
  let work: @Sendable (FolioWorkspace) async throws -> Int?

  /// `work` returns nil when this is no time for it: it is asked again with the next run, whatever its pace.
  public init(_ name: Name, _ pace: Pace, _ work: @escaping @Sendable (FolioWorkspace) async throws -> Int?) {
    self.name = name
    self.pace = pace
    self.work = work
  }
}

extension UpkeepStep.Name {
  public static let conflicts: Self = "conflicts"
  public static let recurring: Self = "recurring"
  public static let trash: Self = "trash"
  public static let versions: Self = "versions"
  public static let attachments: Self = "attachments"
}

extension UpkeepStep {
  /// How long a file nothing names is left alone: an import puts its files before the records that name them.
  static let attachmentAge = Duration.seconds(86_400)

  /// Keeps the texts syncs lost, for a workspace nobody was following.
  public static let conflicts = UpkeepStep(.conflicts, .eachTime) { workspace in try await ConflictKeeper(workspace).keep() }

  public static let versions = UpkeepStep(.versions, .hourly) { workspace in try await VersionWrites(workspace).thin() }

  /// Frees the files nothing names any more. A workspace that ever synced leaves that to sync, which knows what other devices still name.
  public static let attachments = UpkeepStep(.attachments, .daily) { workspace in
    guard let blobs = workspace.blobs, case .released(let count, _) = try await blobs.releaseUnnamed(olderThan: attachmentAge) else { return 0 }
    return count
  }
}

public struct UpkeepReport: Equatable, Sendable {
  public enum Outcome: Equatable, Sendable {
    case done(Int)
    /// The step's error code. It is tried again the next time.
    case failed(String)
  }

  public struct Entry: Equatable, Sendable {
    public let step: UpkeepStep.Name
    public let outcome: Outcome
  }

  /// The steps that were due, in the order they ran.
  public let entries: [Entry]

  public func count(_ step: UpkeepStep.Name) -> Int {
    entries.reduce(0) { total, entry in
      guard entry.step == step, case .done(let count) = entry.outcome else { return total }
      return total + count
    }
  }

  public var failures: [Entry] {
    entries.filter { entry in
      guard case .failed = entry.outcome else { return false }
      return true
    }
  }
}

/// Runs the steps that are due. The app calls `run()` once the first sync of a launch has ended or failed, on returning to the front and about every hour while it
/// is open; how long ago each step ran is kept on the device, so calling it more often costs nothing.
public actor WorkspaceUpkeep {
  private static let hour: Int64 = 3_600_000
  /// Less than a day, so that a step run every morning does not slip to the next one.
  private static let daily: Int64 = 20 * hour

  private let workspace: FolioWorkspace
  private let steps: [UpkeepStep]
  private var isRunning = false

  public init(_ workspace: FolioWorkspace, steps: [UpkeepStep]) {
    self.workspace = workspace
    self.steps = steps
  }

  /// The usual steps in their order: pages are made and thrown away before the files they name are looked at. `imports` and `copies` delete what an import and a restore
  /// left that were stopped by the end of the process, `recurring` makes the pages recurring templates owe and `trash` deletes for good what has been in the trash too
  /// long; each returns how many pages that was.
  public init(
    _ workspace: FolioWorkspace, recurring: @escaping @Sendable (FolioWorkspace) async throws -> Int, trash: @escaping @Sendable (FolioWorkspace) async throws -> Int?
  ) {
    self.init(
      workspace,
      steps: [.conflicts, .imports, .copies, UpkeepStep(.recurring, .eachTime, recurring), UpkeepStep(.trash, .hourly, trash), .versions, .attachments])
  }

  /// The steps with FolioCore's own work in them. `language` is what recurring templates fill their dates in with. `expiry` is asked right before the trash
  /// is looked at, and answers nil while another device may have taken something back that is not here yet.
  public init(_ workspace: FolioWorkspace, language: TemplateLanguage, expiry: @escaping @Sendable () async -> ExpiryClock? = { .device }) {
    self.init(workspace) { workspace in
      let outcome = try await RecurringTemplates(workspace, language: language).run()
      if let failure = outcome.failed.first { throw failure.error }
      return outcome.made.count
    } trash: { workspace in
      guard let clock = await expiry() else { return nil }
      let pages = try await PageWrites(workspace).expireTrash(by: clock).pages
      let templates = try await TemplateWrites(workspace).purgeExpired(by: clock)
      try await FoldStore(workspace).cleanUp()
      return pages + templates
    }
  }

  /// Nil when a run is still going. A step that fails is reported and does not keep the others from running; a cancelled run stops after what it has done.
  @discardableResult
  public func run() async -> UpkeepReport? {
    guard !isRunning else { return nil }
    isRunning = true
    defer { isRunning = false }
    var entries = [UpkeepReport.Entry]()
    let last = (try? await workspace.store.read { transaction in try UpkeepTable.load(in: transaction.database) }) ?? [:]
    for step in steps where isDue(step, last: last[step.name.rawValue]) {
      guard !Task.isCancelled else { break }
      do {
        guard let count = try await step.work(workspace) else { continue }
        entries.append(UpkeepReport.Entry(step: step.name, outcome: .done(count)))
        // Unnoted, it only runs again the next time.
        if step.pace != .eachTime { try? await note(step.name) }
      } catch {
        guard !Task.isCancelled else { break }
        entries.append(UpkeepReport.Entry(step: step.name, outcome: .failed((error as? any ShadowError)?.code ?? FolioError.wrapping(error).code)))
      }
    }
    return UpkeepReport(entries: entries)
  }

  private func isDue(_ step: UpkeepStep, last: Int64?) -> Bool {
    let moment = workspace.moment()
    // A time still to come is from before the device's clock was set right.
    guard let last, last <= moment.millis else { return true }
    switch step.pace {
    case .eachTime: return true
    case .hourly: return moment.millis - last >= Self.hour || CivilDate(Date(timeIntervalSince1970: Double(last) / 1000), in: moment.zone) != moment.today
    case .daily: return moment.millis - last >= Self.daily
    }
  }

  private func note(_ step: UpkeepStep.Name) async throws {
    try await workspace.write { moment, transaction in try UpkeepTable.note(step.rawValue, at: moment.millis, in: transaction.database) }
  }
}

/// When each step last ran on this device.
private enum UpkeepTable {
  static let name = "fo_local_upkeep"

  static func load(in database: Database) throws -> [String: Int64] {
    guard try database.tableExists(name) else { return [:] }
    return try Row.fetchAll(database, sql: "SELECT step, ran_at FROM \(name)").reduce(into: [:]) { $0[$1["step"]] = $1["ran_at"] }
  }

  static func note(_ step: String, at millis: Int64, in database: Database) throws {
    try database.execute(sql: "CREATE TABLE IF NOT EXISTS \(name) (step TEXT PRIMARY KEY, ran_at INTEGER NOT NULL) STRICT, WITHOUT ROWID")
    try database.execute(sql: "INSERT OR REPLACE INTO \(name) (step, ran_at) VALUES (?, ?)", arguments: [step, millis])
  }
}
