import AccrueCore
import Foundation
import ShadowAppShell
import Testing

@testable import Accrue

@MainActor
@Suite("Shadow Accrue diagnostics", TestTimeLimit.quick)
struct AccrueDiagnosticsTests {
  private static let versions: [String: DiagnosticsValue] = ["schemaVersion": .count(AccrueSchema.version)]

  @Test("should report the schema version and whether this device reminds", arguments: [true, false])
  func shouldReportTheSchemaVersionAndReminders(reminds: Bool) throws {
    let suite = "AccrueDiagnosticsTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let summary = AccrueDiagnostics.summary(isDemo: false, reminders: ReminderDeviceSetting(defaults: defaults, remindsByDefault: reminds))

    #expect(summary == Self.versions.merging(["remindsOnThisDevice": .flag(reminds)]) { $1 })
  }

  @Test("should leave the owner's reminder setting out of a report built in the demo")
  func shouldLeaveTheOwnersReminderSettingOutOfTheDemo() throws {
    let suite = "AccrueDiagnosticsTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let summary = AccrueDiagnostics.summary(isDemo: true, reminders: ReminderDeviceSetting(defaults: defaults, remindsByDefault: true))

    #expect(summary == Self.versions)
  }
}
