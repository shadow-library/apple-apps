import FolioCore
import Foundation
import Observation
import ShadowAppShell
import ShadowDesignSystem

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
    /// A field whose values are asked for although the view hides it.
    var hidden: FieldKey?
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
  /// The owner's, or the device's while the workspace names none; an ISO weekday.
  private(set) var firstWeekday = DeviceWeek.start

  var query: Query
  var selection: Set<PageID> = []
  var editing: CellPlace?
  /// How many rows a database in the text of a page shows until more are asked for. Nil shows all.
  var rowLimit: Int?
  /// Rows this window added that have not been loaded yet, so that one can be edited from the moment it shows.
  private(set) var awaited: Set<PageID> = []
  /// Two overlap for a moment when what is loaded changes.
  private var observers = 0
  var isObserving: Bool { observers > 0 }
  private var attempt = 0

  static let inlineRows = 10

  init(database: PageID, style: DatabaseStyle, services: FolioServices, window: FolioWindowModel) {
    self.database = database
    self.style = style
    self.services = services
    self.window = window
    changes = RowChanges(workspace: services.workspace, window: window)
    switch style {
    case .inline(let view):
      query = Query(view: view, day: services.day.today)
      rowLimit = Self.inlineRows
    case .page: query = Query(view: ViewMemory(services.defaults).view(of: database), day: services.day.today)
    }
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
    observers += 1
    failure = nil
    defer { observers -= 1 }
    do {
      for try await loaded in workspace.observe(DatabaseContext.kinds.union([.settings]), { reads in try Self.load(database, query, workspace.moment(), reads) }) {
        isLoading = false
        isGone = loaded.snapshot == nil
        if firstWeekday != loaded.firstWeekday { firstWeekday = loaded.firstWeekday }
        guard loaded.snapshot != snapshot else { continue }
        snapshot = loaded.snapshot
        let rows = Set(loaded.snapshot?.rows.map(\.id) ?? [])
        if !selection.isSubset(of: rows) { selection.formIntersection(rows) }
        awaited.subtract(rows)
        if let editing, !rows.contains(editing.row), !awaited.contains(editing.row) { self.editing = nil }
      }
    } catch is CancellationError {
      return
    } catch {
      isLoading = false
      failure = FolioErrors.presented(error, headline: DatabaseErrors.headline)
    }
  }

  func tryAgain() { attempt += 1 }

  nonisolated private struct Loaded: Equatable {
    let snapshot: DatabaseSnapshot?
    let firstWeekday: Int
  }

  nonisolated private static func load(_ database: PageID, _ query: Query, _ moment: EditMoment, _ reads: IndexReads) throws -> Loaded {
    let firstWeekday = try reads.settings().weekStart ?? DeviceWeek.start
    let context = DatabaseContext(moment, firstWeekday: firstWeekday, formulas: FormulaEngine.compile)
    return Loaded(snapshot: try snapshot(of: database, query, context, reads), firstWeekday: firstWeekday)
  }

  nonisolated private static func snapshot(of database: PageID, _ query: Query, _ context: DatabaseContext, _ reads: IndexReads) throws -> DatabaseSnapshot? {
    let views = try reads.views(of: database)
    let more = Set([query.hidden].compactMap(\.self))
    guard let filter = query.quickFilter, var view = views.first(where: { $0.id == query.view }) ?? views.first else {
      return try DatabaseSnapshot.load(database, view: query.view, search: query.search, more: more, context: context, in: reads)
    }
    view.filter = .all([view.filter, filter].compactMap(\.self))
    return try DatabaseSnapshot.load(database, as: view, search: query.search, more: more, context: context, in: reads)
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

  /// Adds a row where the owner asked for it, from the database's default template when it has one, and lets its title be typed at once.
  func addRow(in group: RowGroup.Key? = nil, at spot: ListSpot<PageID> = .last, cells: [PropertyID: CellValue] = [:]) {
    window.perform(DatabaseErrors.headline) { [self] in
      let templates = try await services.workspace.read { [database] in try RowTemplates.load(for: database, in: $0) }
      let template = templates.templates.first { $0.id == templates.defaultTemplate && $0.variant != nil }
      try await makeRow(from: template, asksFirst: false, NewRowPlace(group: group, spot: spot, cells: cells))
    }
  }

  func startEditing(added row: PageID, in group: RowGroup.Key?) {
    awaited.insert(row)
    if let rowLimit, let count = snapshot?.rows.count, count >= rowLimit { self.rowLimit = count + 1 }
    editing = CellPlace(row: row, field: .title, group: group)
  }

  /// Whether a row that was just added has shown up; one that has not is no longer waited for.
  func stopAwaiting(_ row: PageID) -> Bool {
    guard awaited.remove(row) != nil else { return true }
    if editing?.row == row { editing = nil }
    return false
  }

  func set(_ value: CellValue?, of field: FieldKey, in rows: [PageID]) {
    changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { writes in try await writes.set(value, of: field, in: rows) }
  }

  func setText(_ text: String, of field: FieldKey, in rows: [PageID]) {
    changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { writes in try await writes.setText(text, of: field, in: rows, locale: .autoupdatingCurrent) }
  }

  /// Between groups or board columns, and within one when a spot is named.
  func move(_ rows: [PageID], from source: RowGroup.Key?, to group: RowGroup.Key, at spot: ListSpot<PageID>? = nil) {
    let rows = source == group ? rows : writable(rows, [snapshot?.grouping?.field])
    guard let view = view?.id, !rows.isEmpty else { return }
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRows(rows, from: source, to: group, in: view, at: spot) }
  }

  /// Rows of different groups, each of which leaves its own.
  func move(_ rows: [PageID], from sources: [PageID: RowGroup.Key], to group: RowGroup.Key, at spot: ListSpot<PageID>? = nil) {
    let rows = writable(rows, [snapshot?.grouping?.field])
    guard let view = view?.id, !rows.isEmpty else { return }
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRows(rows, from: sources, to: group, in: view, at: spot) }
  }

  /// Past its neighbors in the owner's order. Steps in quick succession add up.
  func move(_ row: PageID, by step: Int, among siblings: [PageID]) {
    let database = database
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRow(row, by: step, among: siblings, in: database) }
  }

  /// In the owner's order, which shows only while the view sorts by nothing.
  func move(_ rows: [PageID], to spot: ListSpot<PageID>) {
    let database = database
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRows(rows, to: spot, in: database) }
  }

  func move(_ row: PageID, to day: CivilDate) {
    guard let snapshot else { return }
    let (field, end) = (snapshot.dateField, snapshot.endField)
    guard !writable([row], [field, end]).isEmpty else { return }
    changes.apply(LocalizedStringResource("Move Row", table: "Database")) { writes in try await writes.moveRow(row, to: day, of: field, endField: end) }
  }

  func setDays(_ days: ClosedRange<CivilDate>, of row: PageID) {
    guard let snapshot else { return }
    let (field, end) = (snapshot.dateField, snapshot.endField)
    guard !writable([row], [field, end]).isEmpty else { return }
    changes.apply(LocalizedStringResource("Edit Value", table: "Database")) { writes in try await writes.setDays(days, of: field, endField: end, in: row) }
  }

  func duplicate(_ rows: [PageID]) {
    let workspace = services.workspace
    let turn = window.steps.turn
    window.perform(DatabaseErrors.headline) { [changes, database] in
      let copies = try await PageWrites(workspace).duplicateRows(rows, of: database, suffix: String(localized: " copy", table: "Database"))
      changes.register(RowPatch(added: copies, at: workspace.moment().millis), named: LocalizedStringResource("Duplicate", table: "Database"), since: turn)
    }
  }

  func trash(_ rows: [PageID]) {
    selection.subtract(rows)
    let turn = window.steps.turn
    window.perform(DatabaseErrors.headline) { [changes, window] in
      let patch = try await changes.writes.trashRows(rows)
      guard !patch.isEmpty else { return }
      let step = changes.register(patch, named: LocalizedStringResource("Move to Trash", table: "Database"), since: turn)
      let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "Database"), identifier: DatabaseAccessibilityID.undo) { changes.undo(patch, step: step) }
      window.say(LocalizedStringResource("\(patch.rows.count) rows moved to Trash", table: "Database"), systemImage: "trash", action: undo)
    }
  }

  /// Runs a change to how the database is set up. Undo does not cover it; a delete offers to take itself back.
  func configure(_ work: @escaping @MainActor (DatabaseWrites) async throws -> Void) {
    window.perform(DatabaseErrors.headline) { [changes] in try await work(changes.writes) }
  }

  func show(_ view: ViewID) {
    if style == .page { ViewMemory(services.defaults).remember(view, of: database) }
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
  nonisolated init(shown lookup: DatabaseLookup) {
    self.init(
      lookup, locale: .autoupdatingCurrent, yes: String(localized: "Yes", table: "Database"), no: String(localized: "No", table: "Database"),
      untitled: String(localized: "Untitled", table: "Database"))
  }
}
