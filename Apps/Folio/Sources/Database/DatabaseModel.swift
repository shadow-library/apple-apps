import FolioCore
import Foundation
import Observation
import ShadowAppShell

/// One database in one window: the view on screen with its rows, what is selected and edited in it, and everything the owner can do to it. The layouts, the toolbar
/// and the editors all work on this.
@MainActor
@Observable
final class DatabaseModel {
  /// What decides which rows are loaded. A change loads again.
  struct Query: Hashable {
    /// Nil shows the first view.
    var view: ViewID?
    var search = ""
    /// A filter on trial, on top of the view's own and never stored.
    var quickFilter: FilterNode?
    var day: CivilDate
  }

  let database: PageID
  let style: DatabaseStyle
  @ObservationIgnored let services: FolioServices
  @ObservationIgnored let window: FolioWindowModel
  @ObservationIgnored let changes: RowChanges

  /// The last view that loaded, still shown while the next one loads. Its `view` holds a quick filter too; `view` is the stored one.
  private(set) var snapshot: DatabaseSnapshot?
  private(set) var isLoading = true
  private(set) var isGone = false
  private(set) var failure: PresentedError?

  var query: Query
  var selection: Set<PageID> = []
  var editing: CellPlace?
  private var attempt = 0

  init(database: PageID, style: DatabaseStyle, services: FolioServices, window: FolioWindowModel) {
    self.database = database
    self.style = style
    self.services = services
    self.window = window
    changes = RowChanges(workspace: services.workspace, window: window)
    let view: ViewID? = if case .inline(let view) = style { view } else { nil }
    query = Query(view: view, day: services.day.today)
  }

  struct Loading: Hashable {
    let query: Query
    let attempt: Int
  }

  /// The identity of the task that runs `observe`.
  var loading: Loading { Loading(query: query, attempt: attempt) }

  func observe() async {
    let (database, query, workspace) = (database, query, services.workspace)
    isLoading = true
    failure = nil
    do {
      for try await loaded in workspace.observe(DatabaseContext.kinds.union([.settings]), { reads in try Self.load(database, query, workspace.moment(), reads) }) {
        isLoading = false
        isGone = loaded == nil
        guard loaded != snapshot else { continue }
        snapshot = loaded
        let rows = Set(loaded?.rows.map(\.id) ?? [])
        if !selection.isSubset(of: rows) { selection.formIntersection(rows) }
        if let editing, !rows.contains(editing.row) { self.editing = nil }
      }
    } catch is CancellationError {
      return
    } catch {
      isLoading = false
      failure = FolioErrors.presented(error, headline: DatabaseErrors.headline)
    }
  }

  func tryAgain() { attempt += 1 }

  nonisolated private static func load(_ database: PageID, _ query: Query, _ moment: EditMoment, _ reads: IndexReads) throws -> DatabaseSnapshot? {
    let context = DatabaseContext(moment, firstWeekday: try reads.settings().weekStart ?? DeviceWeek.start, formulas: FormulaEngine.compile)
    let views = try reads.views(of: database)
    guard let filter = query.quickFilter, var view = views.first(where: { $0.id == query.view }) ?? views.first else {
      return try DatabaseSnapshot.load(database, view: query.view, search: query.search, context: context, in: reads)
    }
    view.filter = .all([view.filter, filter].compactMap(\.self))
    return try DatabaseSnapshot.load(database, as: view, search: query.search, context: context, in: reads)
  }

  /// The view as it is stored, without a filter on trial.
  var view: ViewRecord? {
    guard let snapshot else { return nil }
    return snapshot.views.first { $0.id == snapshot.view.id } ?? snapshot.view
  }

  /// Properties, options and views stay as they are while it is locked; rows and their values can still change.
  var isLocked: Bool { snapshot?.page.isLocked == true }
  var today: CivilDate { query.day }

  func open(_ row: PageID) { window.navigator.push(.page(row)) }

  /// Adds a row where the owner asked for it and lets its title be typed at once.
  func addRow(in group: RowGroup.Key? = nil, at spot: ListSpot<PageID> = .last, cells: [PropertyID: CellValue] = [:]) {
    let view = view?.id
    window.perform(DatabaseErrors.headline) { [self] in
      let row = try await changes.writes.addRow(to: database, in: view, group: group, at: spot, cells: cells)
      editing = CellPlace(row: row, field: .title, group: group)
    }
  }

  func set(_ value: CellValue?, of field: FieldKey, in rows: [PageID]) {
    changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { writes in try await writes.set(value, of: field, in: rows) }
  }

  func setText(_ text: String, of field: FieldKey, in rows: [PageID]) {
    changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { writes in try await writes.setText(text, of: field, in: rows, locale: .autoupdatingCurrent) }
  }

  /// Between groups or board columns, and within one when a spot is named.
  func move(_ rows: [PageID], from source: RowGroup.Key?, to group: RowGroup.Key, at spot: ListSpot<PageID>? = nil) {
    guard let view = view?.id else { return }
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRows(rows, from: source, to: group, in: view, at: spot) }
  }

  /// In the owner's order, which shows only while the view sorts by nothing.
  func move(_ rows: [PageID], to spot: ListSpot<PageID>) {
    let database = database
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRows(rows, to: spot, in: database) }
  }

  func move(_ row: PageID, to day: CivilDate) {
    guard let snapshot else { return }
    let (field, end) = (snapshot.dateField, snapshot.endField)
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRow(row, to: day, of: field, endField: end) }
  }

  func setDays(_ days: ClosedRange<CivilDate>, of row: PageID) {
    guard let snapshot else { return }
    let (field, end) = (snapshot.dateField, snapshot.endField)
    changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { writes in try await writes.setDays(days, of: field, endField: end, in: row) }
  }

  func duplicate(_ rows: [PageID]) {
    let workspace = services.workspace
    window.perform(DatabaseErrors.headline) {
      let suffix = String(localized: " copy", table: "Database")
      for row in rows { try await PageWrites(workspace).duplicate(row, suffix: suffix) }
    }
  }

  func trash(_ rows: [PageID]) {
    selection.subtract(rows)
    changes.apply(LocalizedStringResource("Move to Trash", table: "Database")) { writes in try await writes.trashRows(rows) }
  }

  /// Runs a change to how the database is set up. Undo does not cover it; a delete offers to take itself back.
  func configure(_ work: @escaping @MainActor (DatabaseWrites) async throws -> Void) {
    window.perform(DatabaseErrors.headline) { [changes] in try await work(changes.writes) }
  }

  func show(_ view: ViewID) {
    guard view != self.view?.id else { return }
    query.view = view
    selection = []
    editing = nil
  }
}

/// The day the device's week starts on, as an ISO weekday, for a workspace that names none.
nonisolated enum DeviceWeek {
  static var start: Int { (Calendar.autoupdatingCurrent.firstWeekday + 5) % 7 + 1 }
}

extension ValueText {
  /// Values in the owner's language, for screens and VoiceOver.
  init(shown lookup: DatabaseLookup) {
    self.init(
      lookup, locale: .autoupdatingCurrent, yes: String(localized: "Yes", table: "Database"), no: String(localized: "No", table: "Database"),
      untitled: String(localized: "Untitled", table: "Database"))
  }
}
