import Foundation
import Testing

@testable import ReaderCore

@Suite("UpdatePolicy", TestTimeLimit.quick)
struct UpdatePolicyTests {
  private static let now = Date(timeIntervalSince1970: 1_796_600_000)

  @Test func shouldDefaultToDailyChecksOnWiFiWithoutAutomaticDownloads() {
    let policy = UpdatePolicy(settings: nil)
    #expect(policy == UpdatePolicy())
    #expect(policy.schedule == .daily)
    #expect(policy.checksOnWiFiOnly)
    #expect(policy.notifiesNewChapters)
    #expect(!policy.downloadsAutomatically)
    #expect(policy.automaticDownloadLimitBytes == 5 * 1_024 * 1_024)
  }

  @Test func shouldReadTheLibrarySettings() {
    var settings = ReaderSettingsRecord()
    settings.checksInBackground = false
    settings.checksOnWiFiOnly = false
    settings.downloadsAutomatically = true
    settings.automaticDownloadLimitBytes = 1_000
    let policy = UpdatePolicy(settings: settings)
    #expect(policy.schedule == .manual)
    #expect(!policy.checksOnWiFiOnly)
    #expect(policy.downloadsAutomatically)
    #expect(policy.automaticDownloadLimitBytes == 1_000)
  }

  @Test func shouldCheckADayAfterTheLastCheckAndNeverOnAManualSchedule() {
    let daily = UpdatePolicy()
    #expect(daily.shouldAutoCheck(now: Self.now, lastChecked: nil))
    #expect(!daily.shouldAutoCheck(now: Self.now, lastChecked: Self.now.addingTimeInterval(-3_600)))
    #expect(daily.shouldAutoCheck(now: Self.now, lastChecked: Self.now.addingTimeInterval(-UpdatePolicy.checkInterval)))
    #expect(daily.shouldAutoCheck(now: Self.now, lastChecked: Self.now.addingTimeInterval(60)))
    let manual = UpdatePolicy(schedule: .manual)
    #expect(!manual.shouldAutoCheck(now: Self.now, lastChecked: nil))
  }

  @Test func shouldHoldAutomaticWorkOnAMeteredNetworkLowPowerOrOffline() {
    let policy = UpdatePolicy()
    #expect(policy.permitsAutomaticWork(DeviceConditions()))
    #expect(!policy.permitsAutomaticWork(DeviceConditions(isMetered: true)))
    #expect(!policy.permitsAutomaticWork(DeviceConditions(isLowPower: true)))
    #expect(!policy.permitsAutomaticWork(DeviceConditions(isOnline: false)))
    #expect(UpdatePolicy(checksOnWiFiOnly: false).permitsAutomaticWork(DeviceConditions(isMetered: true)))
    #expect(!policy.shouldAutoCheck(now: Self.now, lastChecked: nil, conditions: DeviceConditions(isMetered: true)))
  }
}
