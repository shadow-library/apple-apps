import AccrueCore
import CoreGraphics
import Foundation
import ShadowAppShell
import ShadowStore
import ShadowSync
import Testing

@testable import Accrue

@MainActor
@Suite("ReceiptWrites", TestTimeLimit.standard)
struct ReceiptWritesTests {
  @Test("should put the image first, then write the receipt naming it, the expense linking it in one write")
  func attachesInOrder() async throws {
    let context = try await MoneyFixture.context()
    let blobs = FakeReceiptBlobs()
    let photo = try ReceiptFixture.photo()
    let expense = ReceiptFixture.expense(context)

    let written = try await ReceiptWrites.create(
      expense, attaching: photo, blobs: blobs.blobs, writer: context.writer)

    #expect(blobs.puts == 1)
    let receipt = try #require(try await ReceiptFixture.receipts(context).first?.record)
    let blob = try #require(BlobID(receipt.blob.description))
    #expect(blobs.data(of: blob) == photo.data, "the record names the blob that holds the image, verbatim")
    #expect(receipt.contentType == "image/jpeg")
    #expect(receipt.byteCount == photo.data.count)
    #expect(written.receipt == receipt.id)
    #expect(try await MoneyFixture.expenseEntries(context).map(\.record.receipt) == [receipt.id])
  }

  @Test("should add a first receipt to a saved expense, alone or with an edit, and never a second")
  func attachesToASavedExpense() async throws {
    let context = try await MoneyFixture.context()
    let blobs = FakeReceiptBlobs()
    let photo = try ReceiptFixture.photo()
    let saved = try await MoneyFixture.expense(context, 500, note: "Lunch")

    let attached = try await ReceiptWrites.update(saved.id, attaching: photo, blobs: blobs.blobs, writer: context.writer) { _ in }

    let receipt = try #require(try await ReceiptFixture.receipts(context).first?.record)
    #expect(attached.receipt == receipt.id)
    var expected = saved
    expected.receipt = receipt.id
    #expect(attached == expected, "nothing else changed")

    await #expect(throws: ReceiptWriteError.self) {
      try await ReceiptWrites.update(saved.id, attaching: photo, blobs: blobs.blobs, writer: context.writer) { $0.note = "Dinner" }
    }
    #expect(try await ReceiptFixture.receipts(context).count == 1)
    #expect(try await MoneyFixture.liveExpenses(context).first?.note == "Lunch")

    let other = try await MoneyFixture.expense(context, 700)
    let edited = try await ReceiptWrites.update(other.id, attaching: photo, blobs: blobs.blobs, writer: context.writer) { $0.note = "Dinner" }
    #expect(edited.note == "Dinner" && edited.receipt != nil)
  }

  @Test("should keep what is under the fingers in place while a receipt is zoomed, and stay inside the photo")
  func zoomsAroundAPoint() {
    let viewport = CGSize(width: 300, height: 600)
    let middle = CGPoint(x: 150, y: 300)
    #expect(ReceiptZoom.offset(.zero, holding: middle, in: viewport, from: 1, to: 2) == CGPoint(x: 150, y: 300))
    #expect(ReceiptZoom.offset(.zero, holding: .zero, in: viewport, from: 1, to: 2) == .zero)
    #expect(ReceiptZoom.offset(CGPoint(x: 300, y: 600), holding: middle, in: viewport, from: 2, to: 1) == .zero)
  }

  @Test("should write nothing when the image cannot be kept")
  func writesNothingWithoutTheBlob() async throws {
    let context = try await MoneyFixture.context()
    let blobs = FakeReceiptBlobs()
    blobs.failPuts(.file("disk full"))

    await #expect(throws: ReceiptWriteError.self) {
      try await ReceiptWrites.create(
        ReceiptFixture.expense(context), attaching: try ReceiptFixture.photo(), blobs: blobs.blobs, writer: context.writer)
    }

    #expect(try await ReceiptFixture.receipts(context).isEmpty)
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
  }

  @Test("should leave no receipt record when the expense write fails after the image was kept")
  func rollsBackTheRecordWithTheExpense() async throws {
    let context = try await MoneyFixture.context()
    let existing = try await MoneyFixture.expense(context, 500)
    let blobs = FakeReceiptBlobs()
    let refused = ExpenseRecord(
      id: existing.id, amountMinor: 900, currency: MoneyFixture.euro, occurredOn: TestClock.day0, category: MoneyFixture.food, loggedAtMillis: existing.loggedAtMillis)

    let attachment = try ReceiptFixture.photo()
    do throws(ReceiptWriteError) {
      _ = try await ReceiptWrites.create(refused, attaching: attachment, blobs: blobs.blobs, writer: context.writer)
      Issue.record("an expense id already in use is refused")
    } catch {
      guard case .write = error else {
        Issue.record("the write failed, not the blob: \(error)")
        return
      }
    }

    #expect(blobs.puts == 1, "the image was kept first; nothing names it, so the sync kernel removes it in time")
    #expect(try await ReceiptFixture.receipts(context).isEmpty, "no record names the kept image")
    #expect(try await MoneyFixture.expenseEntries(context).map(\.record.receipt) == [nil])
  }

  @Test("should refuse an expense whose moved budget was deleted before the write, leaving no receipt record")
  func refusesADeletedBudget() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    try await context.writer.write { _, transaction in try BudgetEdits.delete(trip, today: TestClock.day0, in: &transaction) }
    var expense = ReceiptFixture.expense(context)
    expense.budget = trip
    let blobs = FakeReceiptBlobs()

    for attachment in [try ReceiptFixture.photo(), nil] {
      do throws(ReceiptWriteError) {
        _ = try await ReceiptWrites.create(expense, attaching: attachment, requiringLive: trip, blobs: blobs.blobs, writer: context.writer)
        Issue.record("a deleted budget is refused")
      } catch {
        guard case .write(let write) = error else {
          Issue.record("the write was refused, not the blob: \(error)")
          continue
        }
        #expect(BudgetCopy.financeError(write) == .budgetAbsent(trip))
      }
    }

    #expect(blobs.puts == 0, "the image is not kept for an expense that would be refused")
    #expect(try await ReceiptFixture.receipts(context).isEmpty)
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
  }

  @Test("should show a refused write with a receipt as the form shows it without one: the deleted budget dropped, a draw named with its threshold")
  func presentsRefusalsLikeTheForm() async throws {
    let context = try await MoneyFixture.context()
    let trip = try await BudgetFixture.create(context, BudgetFixture.trip("Lisbon", from: 0, through: 4))
    let form = ExpenseForm(
      mode: .create, options: try await MoneyFixture.options(context), context: context, locale: BudgetFixture.english,
      receipt: ReceiptDraft(blobs: FakeReceiptBlobs().blobs, reader: nil))
    await form.receipt?.take(ReceiptFixture.png(width: 60, height: 120))
    form.amountText = "12"
    form.budget.override = trip
    try await context.writer.write { _, transaction in try BudgetEdits.delete(trip, today: TestClock.day0, in: &transaction) }

    #expect(await form.save() == nil)
    #expect(form.failure?.headline == WritingErrors.presented(FinanceError.budgetAbsent(trip))?.headline)
    #expect(form.budget.override == nil, "the chip falls back to the rule")
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
    #expect(await form.save() != nil)
    #expect(try await ReceiptFixture.receipts(context).count == 1)

    let world = try await SavingsWorld()
    let draw = ExpenseForm(
      mode: .create, options: try await MoneyFixture.options(world.context), context: world.context, locale: SavingsWorld.english,
      receipt: ReceiptDraft(blobs: FakeReceiptBlobs().blobs, reader: nil))
    await draw.receipt?.take(ReceiptFixture.png(width: 60, height: 120))
    draw.amountText = "50"
    draw.fromSavingsText = "50"
    #expect(await draw.save() == nil)
    let threshold = MoneyText.formatted(SavingsWorld.oneOff, MoneyFixture.euro, locale: .autoupdatingCurrent)
    #expect(draw.failure?.headline == String(localized: "Savings are for one-off purchases: in this budget, \(threshold) or more.", table: "Writing"))
    #expect(try await MoneyFixture.expenseEntries(world.context).isEmpty)
  }

  @Test("should keep the image in the main store's blobs and show it from this device's copy")
  func keepsTheImageInTheVault() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ReceiptVault-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let clock = TestClock(day: 0, minute: 720).accrue(deviceZone: TestClock.utc)
    let store = try AccrueStore.open(try AccrueVault(directory: directory), wallClock: clock.now)
    let context = AccrueScreenContext(store: store, clock: clock)
    try await context.writer.write { _, transaction in
      _ = try AccountSettingsRecord(timeZone: nil).create(in: &transaction)
      _ = try BudgetEdits.create(BudgetDraft(currency: MoneyFixture.euro, period: .monthly), id: MoneyFixture.main, today: TestClock.day0, in: &transaction)
    }
    let blobs = ReceiptBlobs.live(main: store, sync: nil)
    let photo = try ReceiptFixture.photo()

    _ = try await ReceiptWrites.create(
      ReceiptFixture.expense(context), attaching: photo, blobs: blobs, writer: context.writer)

    let receipt = try #require(try await ReceiptFixture.receipts(context).first?.record)
    let blob = try #require(BlobID(receipt.blob.description))
    #expect(try await VaultBlobs(store: store).status(of: blob) == .waitingToUpload, "the image waits for sync's next upload")
    let viewer = ReceiptViewerModel(receiptID: receipt.id, main: store, blobs: blobs)
    await viewer.load()
    guard case .shown(let shown) = viewer.state else {
      Issue.record("this device's copy is shown without sync, not \(viewer.state)")
      return
    }
    #expect(try Data(contentsOf: shown.file) == photo.data)
  }
}
