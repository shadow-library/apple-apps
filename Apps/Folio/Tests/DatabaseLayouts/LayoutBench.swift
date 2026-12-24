import FolioCore
import Foundation
import ShadowCore

@testable import Folio

/// A database of tasks in a workspace in memory: a choice of priority and a due date, with rows as a test asks for.
struct LayoutBench {
  static let today = CivilDate(dayNumber: 20_521)

  let workspace: FolioWorkspace
  let database: PageID
  let priority: PropertyID
  let due: PropertyID
  /// `Low` and `High`.
  let priorities: [OptionID]
  let view: ViewID

  init(_ layout: ViewLayout) async throws {
    workspace = FolioWorkspace(try FolioStore.openInMemory())
    database = try await PageWrites(workspace).createDatabase().page
    let writes = DatabaseWrites(workspace)
    let priority = try await writes.addProperty(PropertyDraft("Priority", .select, options: [OptionDraft("Low"), OptionDraft("High")]), to: database)
    self.priority = priority
    due = try await writes.addProperty(PropertyDraft("Due", .date), to: database)
    priorities = try await workspace.read { try $0.options(of: priority) }.map(\.id)
    view = try await writes.addView("", layout, to: database)
  }

  var writes: DatabaseWrites { DatabaseWrites(workspace) }

  /// `first` and `last` count days from today.
  func add(_ title: String, _ first: Int? = nil, to last: Int? = nil, option: Int? = nil) async throws -> PageID {
    var cells = [PropertyID: CellValue]()
    if let first { cells[due] = .date(DateValue(Self.today.adding(days: first), end: last.map { Self.today.adding(days: $0) })) }
    if let option { cells[priority] = .option(priorities[option]) }
    return try await writes.addRow(to: database, title: title, cells: cells)
  }

  func snapshot(_ change: (inout ViewRecord) -> Void = { _ in }) async throws -> DatabaseSnapshot {
    let (id, database) = (view, database)
    guard var shown = try await workspace.read({ try $0.view(id) }) else { throw CocoaError(.fileNoSuchFile) }
    change(&shown)
    let (view, context) = (shown, DatabaseContext(today: Self.today))
    guard let snapshot = try await workspace.read({ try DatabaseSnapshot.load(database, as: view, context: context, in: $0) }) else { throw CocoaError(.fileNoSuchFile) }
    return snapshot
  }
}
