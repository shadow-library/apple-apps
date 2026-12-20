import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowCore
import ShadowStore

nonisolated enum ExpenseImportSourceError: ShadowError, Equatable {
  case unreadable(String)

  var code: String { "accrue_import.unreadable" }

  var errorDescription: String? {
    switch self {
    case .unreadable(let reason): reason
    }
  }
}

/// A picked file with what the vault makes of it, and what the owner's choices would import.
nonisolated struct ExpenseImportReview: Sendable, Equatable {
  nonisolated struct Total: Sendable, Hashable, Identifiable {
    let currency: CurrencyCode
    let count: Int
    let totalMinor: Int64

    var id: CurrencyCode { currency }
  }

  let name: String
  let file: ExpenseImportFile
  let plan: ExpenseImportPlan
  var choices: ExpenseImportChoices {
    didSet { if choices != oldValue { select() } }
  }
  private(set) var totals: [Total] = []
  private(set) var days: ClosedRange<LocalDate>?
  private(set) var inClosedPeriods = 0
  private(set) var uncategorized = 0
  private(set) var withoutBudget = 0

  init(name: String, file: ExpenseImportFile, plan: ExpenseImportPlan) {
    self.name = name
    self.file = file
    self.plan = plan
    choices = plan.suggestedChoices
    select()
  }

  var count: Int { totals.reduce(0) { $0 + $1.count } }

  /// How many expenses wait for a budget in `currency`.
  func waiting(for currency: CurrencyCode) -> Int {
    plan.items.count { $0.needsBudget && $0.status != .alreadyImported && $0.row.currency == currency }
  }

  private mutating func select() {
    let selected = plan.selected(choices)
    var order = [CurrencyCode]()
    var counts = [CurrencyCode: Int]()
    var sums = [CurrencyCode: Int64]()
    for item in selected {
      let currency = item.row.currency
      if counts[currency] == nil { order.append(currency) }
      counts[currency, default: 0] += 1
      sums[currency] = sums[currency, default: 0].addingReportingOverflow(item.row.amountMinor).partialValue
    }
    totals = order.map { Total(currency: $0, count: counts[$0] ?? 0, totalMinor: sums[$0] ?? 0) }
    let dates = selected.map(\.row.date)
    days = dates.min().flatMap { first in dates.max().map { first...$0 } }
    inClosedPeriods = selected.count(where: \.isInClosedPeriod)
    uncategorized = selected.count(where: \.hasUnknownCategory)
    withoutBudget = plan.items.count { $0.needsBudget && $0.status != .alreadyImported && !choices.newBudgets.contains($0.row.currency) }
  }
}

/// Imports expenses from the JSON file a coding agent wrote: the instructions to hand it, the file's review, the import and undoing it. Nothing is written
/// before the owner confirms the review, and the write plans the file again, so the result counts what it wrote.
@MainActor
@Observable
final class ExpenseImportModel {
  enum Stage: Equatable {
    case start
    case reading
    case refused(PresentedError)
    case reviewing
    case done(ExpenseImportResult)
    case undone
  }

  private(set) var stage = Stage.start
  var review: ExpenseImportReview?
  private(set) var guide: String?
  private(set) var guideFailure: PresentedError?
  private(set) var isWriting = false
  private(set) var failure: PresentedError?
  var isPicking = false
  @ObservationIgnored let context: AccrueScreenContext

  init(context: AccrueScreenContext) {
    self.context = context
  }

  var canImport: Bool { !isWriting && (review?.count ?? 0) > 0 }

  func loadGuide() async {
    do {
      guide = try await ExpenseImporter.guide(today: try await context.today().date, in: context.store)
      guideFailure = nil
    } catch {
      guideFailure = MoneyErrors.read(error)
    }
  }

  /// A cancelled picker changes nothing.
  func picked(_ result: Result<URL, any Error>) async {
    guard case .success(let url) = result, stage != .reading, !isWriting else { return }
    stage = .reading
    review = nil
    failure = nil
    do {
      let today = try await context.today().date
      let file = try await Self.read(url, today: today)
      review = ExpenseImportReview(name: url.lastPathComponent, file: file, plan: try await ExpenseImporter.plan(file, in: context.store))
      stage = .reviewing
    } catch {
      stage = .refused(ImportCopy.refusal(error))
    }
  }

  func startOver() {
    guard !isWriting else { return }
    review = nil
    failure = nil
    stage = .start
  }

  func importExpenses() async {
    guard canImport, stage == .reviewing, let review else { return }
    let zone = context.clock.deviceZone().identifier
    let written = await write { moment, transaction in
      try ExpenseImporter.apply(review.file, choices: review.choices, zone: zone, at: moment, in: &transaction)
    }
    guard let written else { return }
    self.review = nil
    stage = .done(written)
  }

  func undo(_ result: ExpenseImportResult) async {
    guard stage == .done(result) else { return }
    let undone: Void? = await write { moment, transaction in try ExpenseImporter.undo(result, today: moment.today, in: &transaction) }
    guard undone != nil else { return }
    stage = .undone
  }

  private func write<T: Sendable>(_ body: @escaping @Sendable (EditMoment, inout WriteTransaction) throws -> T) async -> T? {
    guard !isWriting else { return nil }
    isWriting = true
    failure = nil
    defer { isWriting = false }
    do {
      return try await context.writer.write(body)
    } catch {
      failure = WritingErrors.presented(error)
      return nil
    }
  }

  /// Reads at most one byte past the limit, so a huge file is refused without being loaded.
  @concurrent
  private nonisolated static func read(_ url: URL, today: LocalDate) async throws -> ExpenseImportFile {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let data: Data
    do {
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      data = try handle.read(upToCount: ExpenseImportFormat.maximumBytes + 1) ?? Data()
    } catch {
      throw ExpenseImportSourceError.unreadable(error.localizedDescription)
    }
    return try ExpenseImportFile.read(data, today: today)
  }
}
