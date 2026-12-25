import AccrueCore
import Foundation
import Observation
import ShadowAppShell
import ShadowStore

@MainActor
@Observable
final class SubscriptionsModel {
  let overview = MoneyFeed<SubscriptionsOverview>()
  private(set) var working: Set<UUID> = []
  private(set) var failure: PresentedError?
  private(set) var notice: String?
  private var confirmed: CycleConfirmation?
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
        overview.follow { MoneyReads.observeSubscriptions(in: store, today: date) }
      }
    } catch {
      overview.fail(error)
    }
  }

  func name(of id: UUID) -> String? {
    overview.state.value?.items.first { $0.subscription.id == id }?.subscription.name
  }

  /// Confirms the cycle due on `nextDue`: the cycle's expense is written once, however many devices confirm it.
  func confirm(_ standing: SubscriptionStanding, locale: Locale) async {
    let subscription = standing.subscription
    let confirmation = CycleConfirmation(subscription: subscription.id, billingDate: standing.nextDue)
    let wrote = await perform(subscription.id) { moment, transaction in
      try SubscriptionCycles.confirm(confirmation, loggedAtMillis: moment.instantMillis, in: &transaction) != nil
    }
    guard let wrote else { return }
    confirmed = wrote ? confirmation : nil
    let day = MoneyDates.text(standing.nextDue, locale: locale)
    notice =
      wrote
      ? String(localized: "\(subscription.name) confirmed for \(day).", table: "Money")
      : String(localized: "Already confirmed for this cycle.", table: "Money")
  }

  var canTakeBack: Bool { notice != nil && confirmed != nil }

  /// Makes the last confirmed cycle due again; refused once its expense was changed or deleted.
  func takeBack() async {
    guard let confirmed else { return }
    let undone: Void? = await perform(confirmed.subscription) { _, transaction in try SubscriptionCycles.takeBack(confirmed, in: &transaction) }
    guard undone != nil else { return }
    notice = String(localized: "The charge is due again.", table: "Money")
  }

  func setActive(_ id: UUID, _ active: Bool) async {
    let changed = await perform(id) { _, transaction in try SubscriptionEdits.update(id, in: &transaction) { $0.active = active } }
    guard changed != nil else { return }
    notice = active ? String(localized: "Subscription resumed.", table: "Money") : String(localized: "Subscription paused.", table: "Money")
  }

  func dismissNotice() {
    notice = nil
    confirmed = nil
    failure = nil
  }

  private func perform<T: Sendable>(_ id: UUID, _ body: @escaping @Sendable (EditMoment, inout WriteTransaction) throws -> T) async -> T? {
    guard !working.contains(id) else { return nil }
    working.insert(id)
    failure = nil
    notice = nil
    confirmed = nil
    defer { working.remove(id) }
    do {
      return try await context.writer.write(body)
    } catch {
      failure = WritingErrors.presented(error)
      return nil
    }
  }
}
