import Foundation
import ShadowCore
import ShadowStore
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("AccrueStore", TestTimeLimit.standard)
struct AccrueStoreTests {
  private func settles(on expected: Bool, _ url: URL) async throws -> Bool {
    for _ in 0..<500 {
      if BackupExclusion.isExcluded(url) == expected { return true }
      try await Task.sleep(for: .milliseconds(20))
    }
    return false
  }

  @Test func shouldOpenEachVaultInItsOwnDirectory() throws {
    let root = try AccrueStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let vaults = root.appending(path: "Vaults", directoryHint: .isDirectory)
    for name in [AccrueVault.defaultName, "Personal"] {
      let vault = try AccrueVault(directory: vaults, name: name)
      _ = try AccrueStore.open(vault)
      #expect(vault.databaseURL.path(percentEncoded: false) == vaults.appending(path: "\(name)/vault.sqlite").path(percentEncoded: false))
      #expect(FileManager.default.fileExists(atPath: vault.databaseURL.path(percentEncoded: false)))
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: vaults.path(percentEncoded: false)).sorted() == ["Default", "Personal"])
  }

  @Test func shouldLeaveTheVaultInDeviceBackupsUntilToldOtherwise() async throws {
    let root = try AccrueStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = try AccrueVault(directory: root)
    let store = try AccrueStore.open(vault)
    let directory = vault.databaseURL.deletingLastPathComponent()
    #expect(!BackupExclusion.isExcluded(directory))
    try store.setExcludedFromBackup(true)
    #expect(try await settles(on: true, directory))
    try store.setExcludedFromBackup(false)
    #expect(try await settles(on: false, directory))
  }

  @Test func shouldReopenTheStoreAsTheSameReplicaWithTheRegistry() throws {
    let root = try AccrueStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = try AccrueVault(directory: root, name: "Personal")
    let first = try AccrueStore.open(vault)
    let second = try AccrueStore.open(vault)
    #expect(first.replica == second.replica)
    #expect(first.registry.canonicalDescription() == AccrueSchema.registry.canonicalDescription())
  }

  @Test func shouldStampWritesWithTheWallClockItIsGiven() async throws {
    let clock = AccrueTestClock()
    let store = try AccrueStore.openInMemory(wallClock: clock.function)
    let changes = try await store.write { transaction in try MoneyReadsFixture.settings().create(in: &transaction) }
    #expect(changes.first?.clock.wallMillis == Int64(clock.function().timeIntervalSince1970 * 1000))
  }

  @Test func shouldRefuseVaultNamesThatEscapeTheDirectory() throws {
    let root = URL(filePath: "/tmp/vaults", directoryHint: .isDirectory)
    for name in ["Default", "Personal 2", "work_log-b", String(repeating: "a", count: 64)] { #expect(try AccrueVault(directory: root, name: name).name == name) }
    for name in ["", ".", "..", ".hidden", " leading", "a/b", "Café", String(repeating: "a", count: 65)] {
      #expect(throws: AccrueVaultError.invalidName(name)) { try AccrueVault(directory: root, name: name) }
    }
  }

  @Test func shouldThrowAStoreErrorWhenAFileBlocksTheVaultDirectory() throws {
    let root = try AccrueStoreFixture.temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try Data().write(to: root.appending(path: "Default"))
    #expect(throws: StoreError.self) { try AccrueStore.open(try AccrueVault(directory: root)) }
  }
}
