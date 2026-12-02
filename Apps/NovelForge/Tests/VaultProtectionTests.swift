import Foundation
import ShadowStore
import Testing

@testable import NovelForge

@Suite("VaultOpener protection", TestTimeLimit.standard)
struct VaultProtectionTests {
  private static func directory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "NovelForgeProtection-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  private static func isExcludedFromBackup(_ directory: URL) throws -> Bool? {
    try URL(filePath: directory.path(percentEncoded: false), directoryHint: .isDirectory).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
  }

  #if !os(macOS)
    /// The simulator keeps no protection class (it reads back nil whatever was set), so the check runs where one sticks: a device.
    nonisolated private static let keepsProtectionClasses: Bool = {
      let probe = FileManager.default.temporaryDirectory.appending(path: "NovelForgeProtectionProbe-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: probe) }
      guard FileManager.default.createFile(atPath: probe.path(percentEncoded: false), contents: Data()) else { return false }
      try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: probe.path(percentEncoded: false))
      let attributes = try? FileManager.default.attributesOfItem(atPath: probe.path(percentEncoded: false))
      return attributes?[.protectionKey] as? FileProtectionType == .complete
    }()

    @Test(
      "should open a file vault with complete-until-first-authentication on the directory and database",
      .enabled(if: keepsProtectionClasses, "this platform keeps no file protection class"))
    func shouldProtectVaultFiles() async throws {
      let directory = Self.directory()
      defer { try? FileManager.default.removeItem(at: directory) }
      let database = directory.appending(path: "vault.sqlite")
      let store = try await VaultOpener.open(.file(database))
      defer { try? store.close() }
      for url in [directory, database] {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        #expect(attributes[.protectionKey] as? FileProtectionType == .completeUntilFirstUserAuthentication, "\(url.lastPathComponent)")
      }
    }
  #endif

  @Test("should open a file vault and set and clear its directory's backup exclusion")
  func shouldToggleBackupExclusion() async throws {
    let directory = Self.directory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try await VaultOpener.open(.file(directory.appending(path: "vault.sqlite")))
    defer { try? store.close() }

    #expect(try Self.isExcludedFromBackup(directory) == false)
    try store.setExcludedFromBackup(true)
    #expect(try Self.isExcludedFromBackup(directory) == true)
    try store.setExcludedFromBackup(false)
    #expect(try Self.isExcludedFromBackup(directory) == false)
  }
}
