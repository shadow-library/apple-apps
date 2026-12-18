import AccrueCore
import Foundation
import ShadowStore
import ShadowTestSupport
import Testing

@testable import Accrue

@Suite("AccrueVaultOpener", TestTimeLimit.standard)
struct AccrueVaultOpenerTests {
  private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "AccrueTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
  }

  @Test("should open the vault under Vaults, kept in the device's backup")
  func opensTheVault() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let vaults = directory.appending(path: "Vaults", directoryHint: .isDirectory)

    _ = try await AccrueVaultOpener.open(.vault(try AccrueVault(directory: vaults)))

    #expect(exists(vaults.appending(path: "Default/vault.sqlite")))
    #expect(!BackupExclusion.isExcluded(vaults.appending(path: "Default", directoryHint: .isDirectory)))
  }

  @Test("should reopen the same vault with the same replica")
  func reopensSameVault() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let vault = try AccrueVault(directory: directory)

    let first = try await AccrueVaultOpener.open(.vault(vault))
    let second = try await AccrueVaultOpener.open(.vault(vault))

    #expect(first.store.replica == second.store.replica)
  }

  @Test("should fail with a typed open failure when a file blocks the vault's directory")
  func failsWhenPathBlocked() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let blocker = directory.appending(path: "Vaults")
    try Data().write(to: blocker)

    await #expect {
      _ = try await AccrueVaultOpener.open(.vault(try AccrueVault(directory: blocker)))
    } throws: { error in
      guard case .openFailed = error as? AccrueVaultOpenError else { return false }
      return true
    }
  }

  @Test("should place the default vault under the bundle's Vaults directory")
  func placesDefaultVault() throws {
    let vault = try AccrueVaultOpener.defaultVault(bundleIdentifier: "com.shadow.apps.accrue")

    #expect(vault.name == AccrueVault.defaultName)
    #expect(vault.directory.pathComponents.suffix(2) == ["com.shadow.apps.accrue", "Vaults"])
    #expect(vault.databaseURL.pathComponents.suffix(4) == ["com.shadow.apps.accrue", "Vaults", "Default", "vault.sqlite"])
  }

  @Test("should refuse a missing bundle identifier as an unavailable location")
  func refusesMissingBundleIdentifier() {
    #expect(throws: AccrueVaultOpenError.locationUnavailable("the app has no bundle identifier")) {
      try AccrueVaultOpener.defaultVault(bundleIdentifier: nil)
    }
  }
}
