import AccrueCore
import Foundation
import ShadowStore
import Testing

@testable import Accrue

@MainActor
@Suite("AccrueWriter", TestTimeLimit.standard)
struct AccrueWriterTests {
  private struct Abandoned: Error {}

  private static func open(_ clock: TestClock, deviceZone: TimeZone = TestClock.berlin) async throws -> AccrueScreenContext {
    AccrueScreenContext(try await AccrueVaultOpener.open(.inMemory, clock: clock.accrue(deviceZone: deviceZone)))
  }

  @Test("should give a write the trusted clock's instant and the device's day")
  func stampsWithTheDeviceZone() async throws {
    let context = try await Self.open(TestClock(day: 0, minute: 23 * 60 + 30))

    let moment = try await context.writer.write { moment, _ in moment }

    #expect(moment.instantMillis == TestClock.millis(day: 0, minute: 23 * 60 + 30))
    #expect(moment.today == TestClock.day(1), "half past midnight in Berlin")
  }

  @Test("should follow the device's zone, whatever zone an earlier build saved")
  func ignoresASavedZone() async throws {
    let context = try await Self.open(TestClock(day: 0, minute: 23 * 60 + 30))
    let settings = AccountSettingsRecord(timeZone: "UTC")
    try await context.writer.write { _, transaction in _ = try settings.create(in: &transaction) }

    #expect(try await context.writer.write { moment, _ in moment.today } == TestClock.day(1), "Berlin is on the next day")
    #expect(try context.today() == AccrueToday(date: TestClock.day(1)))
  }

  @Test("should roll back everything a write did when it throws, and keep a typed refusal's case")
  func rollsBackAWrite() async throws {
    let context = try await Self.open(TestClock(day: 0, minute: 720))
    let expense = ExpenseRecord(id: UUID(), amountMinor: 500, currency: MoneyFixture.euro, occurredOn: TestClock.day0, category: MoneyFixture.food, loggedAtMillis: 0)

    await #expect {
      try await context.writer.write { _, transaction in
        _ = try expense.create(in: &transaction)
        throw Abandoned()
      }
    } throws: { error in
      guard case .store(.aborted(let inner)) = error as? AccrueWriteError else { return false }
      return inner is Abandoned
    }
    await #expect {
      try await context.writer.write { _, transaction in
        _ = try expense.create(in: &transaction)
        throw AccrueRecordError.absent(expense.ref)
      }
    } throws: { error in
      guard case .record(.absent(expense.ref)) = error as? AccrueWriteError else { return false }
      return true
    }
    await #expect {
      try await context.writer.write { moment, transaction in
        _ = try expense.create(in: &transaction)
        _ = try ExpenseEdits.create(expense, today: moment.today, in: &transaction)
      }
    } throws: { error in
      guard case .finance(.expenseExists(expense.id)) = error as? AccrueWriteError else { return false }
      return true
    }
    #expect(try await MoneyFixture.expenseEntries(context).isEmpty)
  }

  @Test("should report a write from a cancelled task as cancelled, with nothing written")
  func reportsCancelledWrites() async throws {
    let context = try await Self.open(TestClock(day: 0, minute: 720))
    let settings = AccountSettingsRecord(timeZone: nil)

    let outcome = await Task { () async -> AccrueWriteError? in
      withUnsafeCurrentTask { $0?.cancel() }
      do throws(AccrueWriteError) {
        try await context.writer.write { _, transaction in _ = try settings.create(in: &transaction) }
        return nil
      } catch {
        return error
      }
    }.value

    guard case .cancelled = outcome else {
      Issue.record("expected a cancelled write, got \(String(describing: outcome))")
      return
    }
    #expect(WritingErrors.presented(AccrueWriteError.cancelled) == nil)
    #expect(try await context.store.read { transaction in try AccountSettingsRecord.read(key: .accountSettings, in: transaction).entry } == nil)
  }
}
