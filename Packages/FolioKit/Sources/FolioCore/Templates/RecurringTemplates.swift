import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// Makes the pages of templates that repeat. For each template it makes the page of the latest day that was due, unless it was made before; days missed before that
/// one are skipped. Everything in such a page has ids worked out from the template and the day, so devices that make it on their own end up with one page.
public struct RecurringTemplates: Sendable {
  public struct Made: Sendable, Equatable {
    public let template: TemplateID
    public let page: PageID
    public let day: CivilDate
  }

  public struct Failure: Sendable, Equatable {
    public let template: TemplateID
    public let error: FolioError
  }

  public struct Outcome: Sendable, Equatable {
    public var made: [Made] = []
    /// Templates that could not make their page, each with the reason; they are tried again at the next run.
    public var failed: [Failure] = []
  }

  private let workspace: FolioWorkspace
  private let language: TemplateLanguage

  public init(_ workspace: FolioWorkspace, language: TemplateLanguage) {
    self.workspace = workspace
    self.language = language
  }

  /// Safe to run at any time and as often as wanted. Run it when the workspace has opened and its first sync has ended or failed, on coming back to the front, and
  /// when the day turns.
  @discardableResult
  public func run() async throws(FolioError) -> Outcome {
    let today = workspace.moment().today
    let due = try await workspace.read { reads in try Self.due(on: today, reads) }
    var outcome = Outcome()
    for item in due {
      do throws(FolioError) {
        if try await make(item) { outcome.made.append(item) }
      } catch {
        outcome.failed.append(Failure(template: item.template, error: error))
      }
    }
    return outcome
  }

  /// Returns false when the page was made between the reading and the writing.
  private func make(_ item: Made) async throws(FolioError) -> Bool {
    let language = language
    return try await workspace.write { moment, transaction in
      guard case .absent = try PageRecord.read(item.page, in: transaction) else { return false }
      let reads = IndexReads(transaction)
      let content = try TemplateContent.load(item.template, in: reads)
      guard content.template.recurrence?.latest(onOrBefore: moment.today) == item.day, let container = try Self.home(of: content.template, reads) else { return false }
      let context = TemplateContext(day: item.day, minute: nil, madeAt: moment.millis, language: language)
      let bundle = try TemplateRunner.make(content, answers: FormAnswers(), in: container, context: context, reads) { old in
        old == content.template.root.uuid ? item.page.uuid : TemplateIDs.copy(of: old, of: item.template, on: item.day)
      }
      try transaction.stamped(as: Self.stamp(item)) { transaction in try BundleWriter.write(bundle, into: container, at: moment.shared(), in: &transaction) }
      return true
    }
  }

  /// Before the day has begun anywhere, so that a device that makes the page after another one did undoes nothing that was done to it since.
  private static func stamp(_ item: Made) -> WriteStamp {
    WriteStamp(date: item.day.date(in: .gmt).addingTimeInterval(-14 * 3600), replica: ReplicaID(derivedID("\(FolioCore.identifier).recurring-stamp", item.page.text)))
  }

  private static func due(on today: CivilDate, _ reads: IndexReads) throws(FolioError) -> [Made] {
    var due = [Made]()
    for template in try reads.templates() {
      guard template.variant.known != nil, let day = template.recurrence?.latest(onOrBefore: today), try home(of: template, reads) != nil else { continue }
      let page = TemplateIDs.page(of: template.id, on: day)
      // A page in the trash is there and one deleted for good is purged: either way it is not made again.
      let state = try reads.run { database in try ReadTransaction(database: database, registry: FolioSchema.registry).state(of: page.ref) }
      if state == nil { due.append(Made(template: template.id, page: page, day: day)) }
    }
    return due
  }

  /// Where a template's pages go: its destination while that is a live place that can take them, else its own database, else the top of the workspace. Nil when its
  /// own database is gone or in the trash, since its rows belong nowhere else.
  static func home(of template: TemplateRecord, _ reads: IndexReads) throws(FolioError) -> PageContainer? {
    if let database = template.database, try !reads.isLive(database) { return nil }
    if let destination = template.destination, try reads.isLive(destination), let page = try reads.page(destination) {
      if page.variant != .database { return .page(destination) }
      if template.variant == .page { return .database(destination) }
    }
    return template.database.map { .database($0) } ?? .workspace
  }
}
