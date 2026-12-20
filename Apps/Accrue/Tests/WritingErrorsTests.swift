import AccrueCore
import Foundation
import ShadowAppShell
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("WritingErrors", TestTimeLimit.quick)
struct WritingErrorsTests {
  private struct Unknown: Error {}

  @Test("should give a refusal the owner's words, with the code underneath")
  func usesTheOwnersWords() {
    let fixed = WritingErrors.presented(AccrueWriteError.finance(.expenseFieldFixed("currency")))

    #expect(
      fixed
        == PresentedError(
          headline: "A saved expense’s currency can’t be changed. Delete it and add it again.", detail: FinanceError.expenseFieldFixed("currency").code))
    #expect(WritingErrors.presented(FinanceError.categoryPermanent(MoneyFixture.uncategorised))?.headline.hasPrefix("Uncategorized and Subscriptions") == true)
    #expect(WritingErrors.presented(AccrueWriteError.finance(.currencyNotBudgeted(MoneyFixture.yen)))?.headline == "You have no budget in JPY. Add one in Budgets first.")
  }

  @Test("should say what a refused refund needs, with the finance code underneath")
  func presentsRefundRefusals() {
    let refused = { (error: FinanceError) in WritingErrors.presented(AccrueWriteError.finance(error)) }

    #expect(refused(.nothingToRefund(UUID())) == PresentedError(headline: "There’s nothing left to refund on this expense.", detail: "accrue_finance.nothing_to_refund"))
    #expect(
      refused(.refundExceedsAmount(refund: 5, amount: 3))
        == PresentedError(headline: "That refund is more than what’s left on the expense.", detail: "accrue_finance.refund_exceeds_amount"))
    #expect(refused(.refundNotPositive(0)) == PresentedError(headline: "A refund has to be more than zero.", detail: "accrue_finance.refund_not_positive"))
  }

  @Test("should say the details were not valid for a refusal the owner has no part in")
  func saysDetailsWereInvalid() {
    let presented = WritingErrors.presented(AccrueWriteError.finance(.customIntervalNotPositive(0)))

    #expect(presented == PresentedError(headline: "Some of the details weren’t valid.", detail: FinanceError.customIntervalNotPositive(0).code))
  }

  @Test("should say the device's date is out of range, naming what to check")
  func presentsClockFailures() {
    let presented = WritingErrors.presented(AccrueWriteError.clock(.dateOutOfRange))

    #expect(presented?.headline.hasPrefix("The date on this device is outside the years Shadow Accrue can record.") == true)
    #expect(presented?.detail == CalendarError.dateOutOfRange.code)
  }

  @Test("should say a record is gone when the write named one that is absent")
  func saysARecordIsGone() {
    let ref = ExpenseRecord.ref(UUID())

    #expect(WritingErrors.presented(AccrueWriteError.record(.absent(ref)))?.headline == "That’s no longer available.")
  }

  @Test("should present a failed store as the shell's store failure, however deep it is wrapped")
  func presentsStoreFailures() {
    let expected = PresentedError(headline: PresentedError.storeHeadline, detail: "store.database")

    #expect(WritingErrors.presented(AccrueWriteError.store(.database("disk full"))) == expected)
    #expect(WritingErrors.presented(AccrueWriteError.record(.store(.database("disk full")))) == expected)
    #expect(WritingErrors.presented(StoreError.database("disk full")) == expected)
  }

  @Test("should show nothing for a cancelled write, however it is wrapped")
  func showsNothingWhenCancelled() {
    #expect(WritingErrors.presented(AccrueWriteError.cancelled) == nil)
    #expect(WritingErrors.presented(CancellationError()) == nil)
    #expect(WritingErrors.presented(StoreError.aborted(CancellationError())) == nil)
    #expect(WritingErrors.presented(AccrueWriteError.record(.store(.aborted(CancellationError())))) == nil)
  }

  @Test("should give a budget refusal the owner's words, with its code underneath")
  func presentsBudgetRefusals() {
    let overlap = WritingErrors.presented(AccrueWriteError.finance(.tripsOverlap(UUID())))

    #expect(overlap == PresentedError(headline: "Trips can’t share a day. Change the dates so they don’t overlap.", detail: "accrue_finance.trips_overlap"))
    #expect(WritingErrors.presented(FinanceError.tripLimitLocked)?.headline == "A trip’s limit can’t be raised once the trip has started.")
    #expect(WritingErrors.presented(FinanceError.currencyTaken(MoneyFixture.euro))?.headline == "There’s already a monthly budget in that currency.")
    #expect(WritingErrors.presented(FinanceError.budgetAbsent(UUID()))?.headline == "That’s no longer available.")
    #expect(WritingErrors.presented(FinanceError.negativeLimit(-1))?.headline == "Some of the details weren’t valid.")
    #expect(WritingErrors.presented(FinanceError.limitChangedThisMonth)?.headline == "This month’s limit has already changed. Raise it again next month.")
    let earliest = MoneyDates.text(TestClock.day(0), locale: .autoupdatingCurrent)
    #expect(WritingErrors.presented(FinanceError.tripStartTooEarly(earliest: TestClock.day(0)))?.headline == "A trip can start on \(earliest) at the earliest.")
  }

  @Test("should give a savings or goal refusal the owner's words, with its code underneath")
  func presentsSavingsRefusals() {
    let refused = { (error: FinanceError) in WritingErrors.presented(AccrueWriteError.finance(error)) }

    #expect(
      refused(.notOneOff(thresholdMinor: 5_000))
        == PresentedError(
          headline: "Savings are for one-off purchases, and this expense is below this budget’s one-off amount.", detail: "accrue_finance.not_one_off"))
    #expect(refused(.savingsInsufficient(availableMinor: 0))?.headline == "Your savings can’t cover that much right now.")
    let buyFrom = MoneyDates.text(TestClock.day(3), locale: .autoupdatingCurrent)
    #expect(
      refused(.coolingOffNotMet(buyFrom: TestClock.day(3)))?.headline
        == String(localized: "This goal can be bought from \(buyFrom), a few days after it was made.", table: "Writing"))
    #expect(refused(.goalLimitReached(maximum: 3))?.headline == "You can have up to 3 goals at once in one currency. Finish or set one aside first.")
    #expect(refused(.goalCurrencyFixed)?.headline == "A goal keeps its currency. Make a new goal instead.")
    #expect(refused(.goalAbsent(UUID()))?.headline == "That’s no longer available.")
    #expect(refused(.goalExists(UUID()))?.headline == "Some of the details weren’t valid.")
  }

  @Test("should fall back to the generic headline for an error it does not know")
  func fallsBack() {
    #expect(WritingErrors.presented(Unknown()) == PresentedError(headline: PresentedError.genericHeadline, detail: nil))
  }

  @Test("should map a write's aborted errors to their typed cases")
  func mapsAbortedErrors() {
    guard case .finance(.overflow) = AccrueWriteError(.aborted(FinanceError.overflow)) else {
      Issue.record("a finance error thrown in a write is a finance error")
      return
    }
    let ref = ExpenseRecord.ref(UUID())
    guard case .record(.absent(ref)) = AccrueWriteError(.aborted(AccrueRecordError.absent(ref))) else {
      Issue.record("a record error thrown in a write is a record error")
      return
    }
    guard case .clock(.dateOutOfRange) = AccrueWriteError(.aborted(CalendarError.dateOutOfRange)) else {
      Issue.record("a calendar error thrown in a write is a clock error")
      return
    }
    guard case .finance(.currencyNotBudgeted(MoneyFixture.yen)) = AccrueWriteError(.aborted(AccrueWriteError.finance(.currencyNotBudgeted(MoneyFixture.yen)))) else {
      Issue.record("a write error thrown in a write keeps its own case")
      return
    }
    guard case .cancelled = AccrueWriteError(.aborted(CancellationError())) else {
      Issue.record("a cancelled write is cancelled")
      return
    }
    guard case .store(.database) = AccrueWriteError(.database("locked")) else {
      Issue.record("a store failure stays one")
      return
    }
  }
}
