import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class CategoriesModel {
  nonisolated struct Snapshot: Sendable, Equatable {
    let overview: CategoriesOverview
    /// The month `overview.thisMonth` totals.
    let month: DateSpan?
  }

  let overview = MoneyFeed<Snapshot>()
  private(set) var working: Set<CategoryKey> = []
  private(set) var failure: PresentedError?
  private(set) var notice: String?
  @ObservationIgnored let context: AccrueScreenContext
  @ObservationIgnored private var runs = LatestRun()

  init(context: AccrueScreenContext) {
    self.context = context
  }

  func run() async {
    let run = runs.begin()
    defer { if runs.isLatest(run) { overview.stop() } }
    var followed: LocalDate?
    do {
      for try await today in context.observeToday() where today.date != followed {
        followed = today.date
        let store = context.store
        let date = today.date
        overview.follow {
          store.observeReads { transaction in
            let book = try MoneyBook.load(from: transaction)
            return Snapshot(overview: try CategoriesOverview.make(book, budgets: try Budgets.live(in: transaction), today: date), month: DateSpan.month(of: date))
          }
        }
      }
    } catch {
      overview.fail(error)
    }
  }

  /// How many of this month's expenses are in a category, whatever their currency.
  func count(of key: CategoryKey) -> Int {
    slices(of: key).reduce(0) { $0 + $1.slice.count }
  }

  /// This month's total of a category in each currency it was spent in.
  func amounts(of key: CategoryKey, locale: Locale) -> [String] {
    slices(of: key).filter { $0.slice.count > 0 }.map { MoneyText.formatted($0.slice.totalMinor, $0.currency, locale: locale) }
  }

  private func slices(of key: CategoryKey) -> [(currency: CurrencyCode, slice: CategorySlice)] {
    (overview.state.value?.overview.thisMonth ?? []).compactMap { month in
      month.categories.first { $0.category == key }.map { (month.currency, $0) }
    }
  }

  /// The names shown are checked here, since a built-in category's is the app's word and never in its record.
  func save(_ name: String, for naming: CategoryNaming) async {
    failure = nil
    notice = nil
    let edited: CategoryKey? = if case .rename(let key, _) = naming { key } else { nil }
    let wanted = Self.folded(name)
    let taken = overview.state.value?.overview.categories.first {
      $0.key != edited && !$0.isArchived && Self.folded(MoneyLabels.categoryName($0.key, label: $0.label)) == wanted
    }
    if let taken {
      failure = WritingErrors.presented(FinanceError.categoryExists(taken.key))
      return
    }
    do {
      _ = try await context.writer.write { _, transaction in
        if let edited {
          try CategoryEdits.rename(edited, to: name, in: &transaction)
        } else {
          try CategoryEdits.add(named: name, in: &transaction)
        }
      }
      notice = edited == nil ? String(localized: "Category added.", table: "Money") : String(localized: "Category renamed.", table: "Money")
    } catch {
      failure = WritingErrors.presented(error)
    }
  }

  private static func folded(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  func setArchived(_ key: CategoryKey, _ archived: Bool) async {
    guard !working.contains(key) else { return }
    working.insert(key)
    failure = nil
    notice = nil
    defer { working.remove(key) }
    let label = MoneyLabels.storedLabel(key)
    do {
      try await context.writer.write { _, transaction in _ = try CategoryEdits.setArchived(key, archived, label: label, in: &transaction) }
      notice =
        archived
        ? String(localized: "Archived. It is hidden from new entries and kept in your history.", table: "Money")
        : String(localized: "Restored.", table: "Money")
    } catch {
      failure = WritingErrors.presented(error)
    }
  }

  /// Records the owner's choice through `CategoryEdits`, nil going back to the default; uncategorised is never a lever, so it is not offered.
  func setEssential(_ key: CategoryKey, _ essential: Bool?) async {
    guard !working.contains(key) else { return }
    working.insert(key)
    failure = nil
    notice = nil
    defer { working.remove(key) }
    let label = MoneyLabels.storedLabel(key)
    do {
      try await context.writer.write { _, transaction in _ = try CategoryEdits.setEssential(key, essential, label: label, in: &transaction) }
      notice =
        switch essential {
        case true?: String(localized: "Marked essential. Goal tips won’t suggest spending less on it.", table: "Money")
        case false?: String(localized: "Not essential. Goal tips may suggest spending a little less on it.", table: "Money")
        case nil: String(localized: "Back to the default.", table: "Money")
        }
    } catch {
      failure = WritingErrors.presented(error)
    }
  }
}
