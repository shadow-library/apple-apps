import Foundation
import ShadowCore

@testable import FolioCore

/// The day every test desk starts on: Monday, 9 March 2026.
enum DatabaseDay {
  static let today = CivilDate(dayNumber: 20_521)
}

extension TestDesk {
  var databases: DatabaseWrites { DatabaseWrites(workspace) }

  func databaseContext(_ formulas: FormulaCompiler? = nil, firstWeekday: Int = 1) -> DatabaseContext {
    DatabaseContext(workspace.moment(), firstWeekday: firstWeekday, formulas: formulas)
  }

  func newDatabase(_ title: String = "Tasks") async throws -> PageID { try await addPage(title, variant: .database) }

  func snapshot(_ database: PageID, _ view: ViewID? = nil, search: String = "", formulas: FormulaCompiler? = nil) async throws -> DatabaseSnapshot {
    let context = databaseContext(formulas)
    guard let snapshot = try await workspace.read({ try DatabaseSnapshot.load(database, view: view, search: search, context: context, in: $0) }) else {
      throw CocoaError(.fileNoSuchFile)
    }
    return snapshot
  }

  /// A view shown without being saved.
  func snapshot(_ database: PageID, formulas: FormulaCompiler? = nil, _ change: (inout ViewRecord) -> Void) async throws -> DatabaseSnapshot {
    var view = ViewRecord.fallback(of: database)
    change(&view)
    let shown = view
    let context = databaseContext(formulas)
    guard let snapshot = try await workspace.read({ try DatabaseSnapshot.load(database, as: shown, context: context, in: $0) }) else { throw CocoaError(.fileNoSuchFile) }
    return snapshot
  }

  func titles(_ database: PageID, _ change: (inout ViewRecord) -> Void = { _ in }) async throws -> [String] { try await snapshot(database, change).rows.map(\.title) }

  func cell(_ property: PropertyID, in row: PageID) async throws -> CellValue? { try await workspace.read { try $0.cells(of: row)[property] } }

  func stored(_ id: PropertyID) async throws -> PropertyRecord? { try await workspace.read { try $0.property(id) } }
  func optionRecords(of property: PropertyID) async throws -> [OptionRecord] { try await workspace.read { try $0.options(of: property) } }
  func stored(_ id: ViewID) async throws -> ViewRecord? { try await workspace.read { try $0.view(id) } }
  func stored(_ id: PageID) async throws -> PageRecord? { try await workspace.read { try $0.page(id) } }
}

/// A database of tasks with a property of every kind a test filters, sorts and groups by.
struct TaskDatabase {
  let desk: TestDesk
  let id: PageID
  let notes: PropertyID
  let points: PropertyID
  let priority: PropertyID
  let labels: PropertyID
  let status: PropertyID
  let due: PropertyID
  let isUrgent: PropertyID
  /// `Low`, `Medium`, `High`.
  let priorities: [OptionID]
  /// `Home`, `Work`.
  let labelOptions: [OptionID]
  /// `To Do`, `Doing`, `Done`.
  let statuses: [OptionID]

  static func make(in desk: TestDesk? = nil) async throws -> TaskDatabase {
    let desk = try desk ?? TestDesk()
    let writes = desk.databases
    let id = try await desk.newDatabase()
    let notes = try await writes.addProperty(PropertyDraft("Notes", .text), to: id)
    let points = try await writes.addProperty(PropertyDraft("Points", .number), to: id)
    let priority = try await writes.addProperty(PropertyDraft("Priority", .select, options: ["Low", "Medium", "High"].map { OptionDraft($0) }), to: id)
    let labels = try await writes.addProperty(PropertyDraft("Labels", .multiSelect, options: ["Home", "Work"].map { OptionDraft($0) }), to: id)
    let status = try await writes.addProperty(PropertyDraft("Status", .status, options: OptionDraft.statuses(todo: "To Do", active: "Doing", done: "Done")), to: id)
    let due = try await writes.addProperty(PropertyDraft("Due", .date), to: id)
    let urgent = try await writes.addProperty(PropertyDraft("Urgent", .checkbox), to: id)
    return TaskDatabase(
      desk: desk, id: id, notes: notes, points: points, priority: priority, labels: labels, status: status, due: due, isUrgent: urgent,
      priorities: try await desk.optionRecords(of: priority).map(\.id), labelOptions: try await desk.optionRecords(of: labels).map(\.id),
      statuses: try await desk.optionRecords(of: status).map(\.id))
  }

  @discardableResult
  func add(_ title: String, _ cells: [PropertyID: CellValue] = [:]) async throws -> PageID { try await desk.databases.addRow(to: id, title: title, cells: cells) }
}

extension CellValue {
  static func words(_ text: String) -> CellValue { .text(RichText(text)) }
  static func day(_ day: CivilDate) -> CellValue { .date(DateValue(day)) }
}

/// Adds up the fields a formula names by id with spaces between, or gives the text after `text:`.
struct SumFormula: CompiledFormula {
  static let compile: FormulaCompiler = { SumFormula($0) }

  let source: String
  let references: Set<FieldKey>

  init(_ source: String) {
    self.source = source
    references = source.hasPrefix("text:") ? [] : Set(source.split(separator: " ").compactMap { FieldKey(String($0)) })
  }

  func value(for row: FormulaRow) -> ComputedValue {
    if source.hasPrefix("text:") { return .text(String(source.dropFirst(5))) }
    var sum: Decimal = 0
    for field in references {
      switch row.value(field) {
      case .number(let number): sum += number
      case .error(let code): return .error(code)
      default: break
      }
    }
    return .number(sum)
  }
}

struct DatabaseRandom: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
    return mixed ^ (mixed >> 31)
  }
}
