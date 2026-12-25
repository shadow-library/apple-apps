import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import ShadowSync
import ShadowSyncRuntime
import Synchronization
import Testing

@testable import Folio

@MainActor
@Suite("Settings logic", TestTimeLimit.standard)
struct SettingsLogicTests {
  @Test("should say what a check found, one line for each kind of trouble, and nothing for a sound workspace")
  func shouldListFindings() async throws {
    let bench = try await LibraryBench()
    let health = WorkspaceHealth(bench.workspace)
    #expect(HealthFinding.all(in: try await health.check()).isEmpty)
    let absent = FileReference(blob: .random(), name: "a.png", type: "public.png", bytes: 300)
    try await bench.workspace.write { _, transaction in
      try PageRecord.edit(bench.home, in: &transaction) {
        $0.place = PagePlace(.page(.new()), rank: .first)
        $0.cover = .image(absent, offset: 0)
      }
    }
    #expect(HealthFinding.all(in: try await health.check()) == [.lost(1), .missingFiles(1, bytes: 300)])
    let keys = [HealthFinding.lost(1), .unreadable(1), .unseenBlocks(1), .looseBlocks(1), .missingFiles(1, bytes: 1)].map(\.key)
    #expect(keys == SettingsAccessibilityID.findingKeys)
  }

  @Test("should not move pages while the ones they are in may still arrive")
  func shouldHoldTheRepairWhilePagesArrive() {
    #expect(WorkspaceCheckup.mayMend(during: .off) && WorkspaceCheckup.mayMend(during: .upToDate) && WorkspaceCheckup.mayMend(during: .attentionNeeded(.quotaFull)))
    #expect(!WorkspaceCheckup.mayMend(during: .syncing) && !WorkspaceCheckup.mayMend(during: .attentionNeeded(.awaitingKey)))
    #expect(!WorkspaceCheckup.mayMend(during: .attentionNeeded(.keysMissing(replicas: []))) && !WorkspaceCheckup.mayMend(during: .attentionNeeded(.storageUnreachable)))
  }

  @Test("should bring lost pages back into a folder and check again")
  func shouldMend() async throws {
    let bench = try await LibraryBench()
    try await bench.workspace.write { _, transaction in try PageRecord.edit(bench.home, in: &transaction) { $0.place = PagePlace(.page(.new()), rank: .first) } }
    let checkup = WorkspaceCheckup(workspace: bench.workspace)
    await checkup.check()
    #expect(checkup.report?.orphanedPages == 1 && checkup.work == nil)
    await checkup.mend(folderTitle: "Recovered Pages")
    #expect(checkup.repair?.pages == 1 && checkup.report?.needsRepair == false && checkup.failure == nil)
    let folder = try #require(checkup.repair?.folder)
    #expect(try await bench.workspace.read { try $0.page(folder)?.title } == "Recovered Pages")
  }

  @Test("should say what a shorter stay in the trash takes, pages and templates each when there are any")
  func shouldSayWhatAShorterStayTakes() async throws {
    let time = Mutex(Date(timeIntervalSince1970: 1_780_000_000))
    let clock: @Sendable () -> Date = { time.withLock { $0 } }
    let workspace = FolioWorkspace(try FolioStore.openInMemory(wallClock: clock), clock: clock)
    let page = try await PageWrites(workspace).createPage(PageDraft(title: "Old"), in: .workspace).page
    try await PageWrites(workspace).trash([page])
    time.withLock { $0 += 10 * 86_400 }
    let moment = workspace.moment()
    let reach = try await workspace.read { try TrashReach.load(days: 7, at: moment, in: $0) }
    #expect(reach.pages == 1 && reach.templates == 0, "by the workspace’s clock, not by the device’s")
    let words = SettingsWords.goingSooner(reach)
    #expect(words.contains("trash that long") && !words.contains("templates"))
    #expect(words.count { $0 == "." } == 2)
  }

  @Test("should name the days of the week from Monday")
  func shouldNameWeekdays() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    #expect((1...7).map { WeekStartNames.name(of: $0, in: calendar) } == ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"])
  }

  @Test("should name every page, tab and choice as the flows know them")
  func shouldKeepKeys() {
    #expect(SettingsPage.allCases.map(\.rawValue) == SettingsAccessibilityID.pageKeys)
    #expect(AppAppearance.allCases.map(\.rawValue) == SettingsAccessibilityID.appearanceKeys)
    #expect([SettingsTabs.Tab.general, .sync, .data, .recovery, .about].map(\.id) == SettingsAccessibilityID.tabKeys)
    #expect(OnboardingAccessibilityID.fixed.allSatisfy { $0.split(separator: ".").count == 4 })
  }

  @Test("should say only what is true of the app about what leaves the device, in the family's order")
  func shouldDisclose() {
    #expect(AboutDisclosure.folio.map(\.id) == ["sync", "sync-keychain", "storage-accounts", "nothing-else"])
  }

  @Test("should name what failed in one order, with its code")
  func shouldNameFailedUpkeep() {
    let line = UpkeepWords.line([.versions: "b", .recurring: "a", "later": "c"])
    #expect(line.contains("(a)") && line.contains("(b)") && line.contains("(c)"))
    #expect(line == UpkeepWords.line([.recurring: "a", "later": "c", .versions: "b"]))
  }
}
