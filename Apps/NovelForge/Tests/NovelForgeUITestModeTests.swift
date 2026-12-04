import Foundation
import NovelForgeCore
import ShadowAppShell
import ShadowCore
import ShadowStore
import Testing

@testable import NovelForge

@Suite("NovelForgeUITestMode", TestTimeLimit.standard)
struct NovelForgeUITestModeTests {
  private func mode(scenario: String? = nil, clock: UITestLaunchOptions.Clock = .system, timeZone: TimeZone? = nil, directory: URL? = nil) throws -> NovelForgeUITestMode {
    let options = try UITestLaunchOptions(scenario: scenario, clock: clock, timeZone: timeZone, vault: directory == nil ? .memory : .disk, runID: directory == nil ? nil : "run-1")
    return try NovelForgeUITestMode(options: options) { directory }
  }

  private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "NovelForgeUITestModeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func database(of location: StoreLocation) -> URL? {
    guard case .file(let url) = location else { return nil }
    return url
  }

  private func novels(in store: VaultStore) async throws -> [EntityRef] {
    try await store.read { transaction in try transaction.states(ofKind: NovelForgeKind.novel.entityKind, scope: .vault).map(\.ref) }
  }

  @Test("should leave the vault to XCTest's memory store when the launch is no UI test")
  func shouldLeaveTheVaultInMemoryWithoutAUITest() throws {
    #expect(NovelForgeUITestMode.current == nil, "a hosted test is launched without -ShadowUITest")
    #expect(database(of: try VaultOpener.appLocation()) == nil)
  }

  @Test("should refuse a scenario Novel Forge does not have")
  func shouldRefuseAnUnknownScenario() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestScenario", value: "everything-default")) {
      try mode(scenario: "everything-default")
    }
  }

  @Test("should refuse a fixed clock, which Novel Forge does not read")
  func shouldRefuseAFixedClock() {
    let instant = Date(timeIntervalSince1970: 1_780_000_000)
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestNow", value: instant.formatted(.iso8601))) {
      try mode(clock: .fixed(instant, .frozen))
    }
  }

  @Test("should refuse a time zone, which Novel Forge does not read")
  func shouldRefuseATimeZone() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestTimeZone", value: "Europe/Berlin")) {
      try mode(timeZone: TimeZone(identifier: "Europe/Berlin"))
    }
  }

  @Test("should open a memory vault without a disk vault, and the run's directory with one")
  func shouldPlaceTheVault() throws {
    #expect(database(of: try mode().location()) == nil)
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(database(of: try mode(directory: directory).location()) == directory.appending(path: "vault.sqlite"))
  }

  @Test("should seed a disk vault once, keep what a relaunch finds, and refuse another scenario for it")
  func shouldSeedADiskVaultOnce() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let drafted = try mode(scenario: "drafted-chapter", directory: directory)
    let location = try drafted.location()
    let store = try await VaultOpener.open(location)

    try await drafted.seed(store, at: location)
    try await store.writeDomain { transaction throws(DomainError) in _ = try Library.create(NewNovel(title: "Written in the flow"), in: &transaction) }
    try await drafted.seed(store, at: location)

    #expect(try await novels(in: store).count == 2)
    let marker = try #require(NovelForgeUITestMode.marker(at: location))
    #expect(try String(contentsOf: marker, encoding: .utf8) == "drafted-chapter")
    await #expect(throws: VaultOpenError.self) { try await mode(scenario: "fresh", directory: directory).seed(store, at: location) }
    try store.close()
  }

  @Test("should seed a memory vault with its scenario and write nothing without one")
  func shouldSeedAMemoryVault() async throws {
    let seeded = try await VaultOpener.open(.inMemory)
    try await mode(scenario: "drafted-chapter").seed(seeded, at: .inMemory)
    let bare = try await VaultOpener.open(.inMemory)
    try await mode().seed(bare, at: .inMemory)

    #expect(try await novels(in: seeded).count == 1)
    #expect(try await novels(in: bare).isEmpty)
    #expect(NovelForgeUITestMode.marker(at: .inMemory) == nil)
  }
}
