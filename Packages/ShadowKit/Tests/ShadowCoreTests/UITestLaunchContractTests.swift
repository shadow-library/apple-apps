import Foundation
import ShadowCore
import Testing

@Suite("UITestLaunchOptions", TestTimeLimit.quick)
struct UITestLaunchContractTests {
  private static let now = Date(timeIntervalSince1970: 1_774_987_200)
  private static let zone = "uitest-20261126-101500-f042187"
  private static let runID = "20261126-101500-f042187"

  @Test("should encode every option in a fixed order")
  func shouldEncodeEveryOptionInFixedOrder() throws {
    let options = try UITestLaunchOptions(
      scenario: "money-history", clock: .fixed(Self.now, .running), timeZone: TimeZone(identifier: "Europe/Copenhagen"), vault: .disk, runID: Self.runID,
      vaultKey: "memoir.close.relaunch", sync: .cloudKitPaused(zone: Self.zone), appearance: .dark, animations: .on)
    #expect(
      options.arguments == [
        "-ShadowUITest", "YES", "-ShadowUITestScenario", "money-history", "-ShadowUITestNow", "2026-03-31T20:00:00Z", "-ShadowUITestClock", "running",
        "-ShadowUITestTimeZone", "Europe/Copenhagen", "-ShadowUITestVault", "disk", "-ShadowUITestRunID", Self.runID, "-ShadowUITestVaultKey",
        "memoir.close.relaunch", "-ShadowUITestSync", "cloudkit-paused", "-ShadowUITestZone", Self.zone, "-ShadowUITestAppearance", "dark",
        "-ShadowUITestAnimations", "on",
      ])
  }

  @Test("should encode the defaults explicitly")
  func shouldEncodeDefaultsExplicitly() throws {
    let options = try UITestLaunchOptions()
    #expect(options.arguments == ["-ShadowUITest", "YES", "-ShadowUITestVault", "memory", "-ShadowUITestSync", "inert", "-ShadowUITestAnimations", "off"])
  }

  @Test("should leave no argument without a flag before it, so AppKit pairs every flag with its own value")
  func shouldPairEveryArgumentWithAFlag() throws {
    let zone = TimeZone(identifier: "Europe/Copenhagen")
    let combinations: [UITestLaunchOptions] = [
      try UITestLaunchOptions(),
      try UITestLaunchOptions(
        scenario: "fresh", clock: .fixed(Self.now, .running), timeZone: zone, vault: .disk, runID: Self.runID, vaultKey: "memoir.a", appearance: .dark, animations: .on),
      try UITestLaunchOptions(runID: Self.runID, sync: .cloudKitPaused(zone: Self.zone)),
    ]
    for options in combinations {
      let arguments = options.arguments
      #expect(arguments.count.isMultiple(of: 2), "\(arguments)")
      for (index, argument) in arguments.enumerated() {
        let isFlag = index.isMultiple(of: 2)
        #expect(argument.hasPrefix("-") == isFlag, "\(argument) at \(index) in \(arguments)")
      }
    }
  }

  @Test("should decode the base flag with or without its value")
  func shouldDecodeBaseFlagWithItsValue() throws {
    #expect(try UITestLaunchOptions(arguments: ["-ShadowUITest", "YES", "-ShadowUITestScenario", "fresh"]).scenario == "fresh")
    #expect(try UITestLaunchOptions(arguments: ["-ShadowUITest", "YES"]) == (try UITestLaunchOptions()))
  }

  @Test("should decode the bare flag to the defaults")
  func shouldDecodeBareFlagToDefaults() throws {
    let options = try UITestLaunchOptions(arguments: ["-ShadowUITest"])
    #expect(options == (try UITestLaunchOptions()))
    #expect(options.vault == .memory)
    #expect(options.sync == .inert)
    #expect(options.animations == .off)
    #expect(options.clock == .system)
    #expect(options.scenario == nil)
    #expect(options.appearance == nil)
    #expect(options.vaultKey == nil)
  }

  @Test("should round trip every combination of modes")
  func shouldRoundTripEveryCombinationOfModes() throws {
    let clocks: [UITestLaunchOptions.Clock] = [.system, .fixed(Self.now, .frozen), .fixed(Self.now, .running)]
    let syncs: [UITestLaunchOptions.Sync] = [.inert, .cloudKit(zone: Self.zone), .cloudKitPaused(zone: Self.zone)]
    let appearances: [UITestLaunchOptions.Appearance?] = [nil, .light, .dark]
    let zones: [TimeZone?] = [nil, TimeZone(identifier: "America/New_York"), TimeZone(identifier: "UTC"), TimeZone(identifier: "Etc/UTC")]
    for clock in clocks {
      for sync in syncs {
        for appearance in appearances {
          for vault in UITestLaunchOptions.Vault.allCases {
            for animations in UITestLaunchOptions.Animations.allCases {
              for zone in zones {
                for scenario in [nil, "fresh", "a"] {
                  for vaultKey in vault == .disk ? [nil, "memoir.close.relaunch"] : [nil] {
                    let options = try UITestLaunchOptions(
                      scenario: scenario, clock: clock, timeZone: zone, vault: vault, runID: Self.runID, vaultKey: vaultKey, sync: sync, appearance: appearance,
                      animations: animations)
                    #expect(try UITestLaunchOptions(arguments: options.arguments) == options)
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  @Test("should ignore arguments that are not UI-test flags")
  func shouldIgnoreOtherArguments() throws {
    let arguments = [
      "/path/to/Memoir", "-AppleLanguages", "(en)", "-ShadowDemo", "-ShadowUITest", "-AppleLocale", "en_US", "-ShadowUITestScenario", "fresh", "-NSTreatUnknownArgumentsAsOpen",
      "NO",
    ]
    let options = try UITestLaunchOptions(arguments: arguments)
    #expect(options.scenario == "fresh")
  }

  @Test("should default a fixed clock to frozen")
  func shouldDefaultFixedClockToFrozen() throws {
    let options = try UITestLaunchOptions(arguments: ["-ShadowUITest", "-ShadowUITestNow", "2026-03-31T20:00:00Z"])
    #expect(options.clock == .fixed(Self.now, .frozen))
  }

  @Test("should tell whether UI-test mode is requested")
  func shouldTellWhetherRequested() {
    #expect(UITestLaunchOptions.isRequested(by: ["app", "-ShadowUITest"]))
    #expect(!UITestLaunchOptions.isRequested(by: ["app", "-ShadowUITestScenario", "fresh"]))
  }

  @Test(
    "should refuse malformed arguments",
    arguments: [
      (["-ShadowDemo"], UITestLaunchError.notRequested),
      (["-ShadowUITestScenario", "fresh"], .notRequested),
      (["-ShadowUITest", "-ShadowUITestColour", "red"], .unknownFlag("-ShadowUITestColour")),
      (["-ShadowUITest", "-ShadowUITestScenarioX", "fresh"], .unknownFlag("-ShadowUITestScenarioX")),
      (["-ShadowUITest", "-ShadowUITest"], .duplicateFlag("-ShadowUITest")),
      (["-ShadowUITest", "-ShadowUITestVault", "memory", "-ShadowUITestVault", "memory"], .duplicateFlag("-ShadowUITestVault")),
      (["-ShadowUITest", "-ShadowUITestScenario"], .missingValue(flag: "-ShadowUITestScenario")),
      (["-ShadowUITest", "-ShadowUITestScenario", "-ShadowUITestVault", "disk"], .missingValue(flag: "-ShadowUITestScenario")),
      (["-ShadowUITest", "-ShadowUITestClock", "running"], .clockWithoutNow),
      (["-ShadowUITest", "-ShadowUITestZone", "uitest-a"], .zoneWithoutCloudKit),
      (["-ShadowUITest", "-ShadowUITestSync", "inert", "-ShadowUITestZone", "uitest-a"], .zoneWithoutCloudKit),
      (["-ShadowUITest", "-ShadowUITestSync", "cloudkit", "-ShadowUITestRunID", "r1"], .cloudKitWithoutZone),
      (["-ShadowUITest", "-ShadowUITestSync", "cloudkit-paused", "-ShadowUITestRunID", "r1"], .cloudKitWithoutZone),
      (["-ShadowUITest", "-ShadowUITestSync", "cloudkit", "-ShadowUITestZone", "uitest-a"], .cloudKitWithoutRunID),
      (["-ShadowUITest", "-ShadowUITestSync", "cloudkit", "-ShadowUITestZone", "vault-default", "-ShadowUITestRunID", "r1"], .zoneOutsideUITest("vault-default")),
      (["-ShadowUITest", "-ShadowUITestSync", "cloudkit", "-ShadowUITestZone", "UITEST-a", "-ShadowUITestRunID", "r1"], .zoneOutsideUITest("UITEST-a")),
      (["-ShadowUITest", "-ShadowUITestVault", "disk"], .diskVaultWithoutRunID),
      (["-ShadowUITest", "-ShadowUITestVaultKey", "memoir.a"], .vaultKeyWithoutDiskVault),
      (["-ShadowUITest", "-ShadowUITestVault", "memory", "-ShadowUITestVaultKey", "memoir.a"], .vaultKeyWithoutDiskVault),
      (["-ShadowUITest", "-ShadowUITestVault", "disk", "-ShadowUITestRunID", "r1", "-ShadowUITestVaultKey"], .missingValue(flag: "-ShadowUITestVaultKey")),
    ] as [([String], UITestLaunchError)])
  func shouldRefuseMalformedArguments(arguments: [String], error: UITestLaunchError) {
    #expect(throws: error) { try UITestLaunchOptions(arguments: arguments) }
  }

  @Test(
    "should refuse invalid values",
    arguments: [
      ("-ShadowUITestScenario", ""),
      ("-ShadowUITestScenario", "Fresh"),
      ("-ShadowUITestScenario", "money history"),
      ("-ShadowUITestScenario", "money_history"),
      ("-ShadowUITestScenario", "-fresh"),
      ("-ShadowUITestScenario", "café"),
      ("-ShadowUITestScenario", String(repeating: "a", count: 41)),
      ("-ShadowUITestRunID", "run/1"),
      ("-ShadowUITestNow", "2026-03-31T20:00:00"),
      ("-ShadowUITestNow", "2026-03-31T20:00:00+01:00"),
      ("-ShadowUITestNow", "2026-03-31T20:00:00.500Z"),
      ("-ShadowUITestNow", "2026-02-30T20:00:00Z"),
      ("-ShadowUITestNow", "2026-03-31t20:00:00z"),
      ("-ShadowUITestNow", "yesterday"),
      ("-ShadowUITestTimeZone", "GMT+1"),
      ("-ShadowUITestTimeZone", "GMT+0100"),
      ("-ShadowUITestTimeZone", "Mars/Olympus"),
      ("-ShadowUITestTimeZone", ""),
      ("-ShadowUITestVault", "cloud"),
      ("-ShadowUITestSync", "icloud"),
      ("-ShadowUITestAppearance", "auto"),
      ("-ShadowUITestAnimations", "true"),
      ("-ShadowUITestClock", "paused"),
      ("-ShadowUITestVaultKey", ""),
      ("-ShadowUITestVaultKey", ".memoir"),
      ("-ShadowUITestVaultKey", ".."),
      ("-ShadowUITestVaultKey", "Memoir.close"),
      ("-ShadowUITestVaultKey", "memoir/close"),
      ("-ShadowUITestVaultKey", "memoir_close"),
      ("-ShadowUITestVaultKey", String(repeating: "a", count: 97)),
    ])
  func shouldRefuseInvalidValues(flag: String, value: String) {
    var arguments = ["-ShadowUITest", flag, value]
    if flag == "-ShadowUITestClock" { arguments += ["-ShadowUITestNow", "2026-03-31T20:00:00Z"] }
    #expect(throws: UITestLaunchError.invalidValue(flag: flag, value: value)) { try UITestLaunchOptions(arguments: arguments) }
  }

  @Test(
    "should refuse a zone whose name after the prefix is empty or malformed",
    arguments: ["uitest-", "uitest-A", "uitest-a b", "uitest-a/b", "uitest-" + String(repeating: "a", count: 65)])
  func shouldRefuseMalformedZone(zone: String) {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestZone", value: zone)) {
      try UITestLaunchOptions(runID: Self.runID, sync: .cloudKit(zone: zone))
    }
  }

  @Test("should refuse building options the decoder would refuse")
  func shouldRefuseBuildingOptionsTheDecoderWouldRefuse() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestScenario", value: "Fresh")) { try UITestLaunchOptions(scenario: "Fresh") }
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestNow", value: "2026-03-31T20:00:00Z")) {
      try UITestLaunchOptions(clock: .fixed(Self.now.addingTimeInterval(0.25), .frozen))
    }
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestTimeZone", value: "GMT+0100")) {
      try UITestLaunchOptions(timeZone: TimeZone(secondsFromGMT: 3600))
    }
    #expect(throws: UITestLaunchError.cloudKitWithoutRunID) { try UITestLaunchOptions(sync: .cloudKit(zone: Self.zone)) }
    #expect(throws: UITestLaunchError.zoneOutsideUITest("vault-default")) { try UITestLaunchOptions(runID: Self.runID, sync: .cloudKit(zone: "vault-default")) }
    #expect(throws: UITestLaunchError.diskVaultWithoutRunID) { try UITestLaunchOptions(vault: .disk) }
    #expect(throws: UITestLaunchError.vaultKeyWithoutDiskVault) { try UITestLaunchOptions(runID: Self.runID, vaultKey: "memoir.a") }
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestVaultKey", value: "-a")) {
      try UITestLaunchOptions(vault: .disk, runID: Self.runID, vaultKey: "-a")
    }
  }

  @Test("should give every refusal its own code")
  func shouldGiveEveryRefusalItsOwnCode() {
    let errors: [UITestLaunchError] = [
      .notRequested, .unknownFlag("x"), .duplicateFlag("x"), .missingValue(flag: "x"), .invalidValue(flag: "x", value: "y"), .clockWithoutNow, .zoneOutsideUITest("x"),
      .zoneWithoutCloudKit, .cloudKitWithoutZone, .cloudKitWithoutRunID, .diskVaultWithoutRunID, .vaultKeyWithoutDiskVault,
    ]
    #expect(Set(errors.map(\.code)).count == errors.count)
    #expect(errors.allSatisfy { $0.code.hasPrefix("uitest-launch.") && $0.errorDescription?.isEmpty == false })
  }

  @Test("should accept names up to forty characters of a-z, 0-9 and hyphen")
  func shouldAcceptValidNames() {
    #expect(UITestName.isValid("a"))
    #expect(UITestName.isValid("0-a"))
    #expect(UITestName.isValid(String(repeating: "z", count: 40)))
    #expect(!UITestName.isValid(String(repeating: "z", count: 41)))
    #expect(!UITestName.isValid("a.b"))
  }

  @Test("should accept vault keys up to ninety-six characters of a-z, 0-9, dot and hyphen, starting with a letter or digit")
  func shouldAcceptValidVaultKeys() {
    for key in ["a", "0", "memoir.close.period-due", "a.-b", String(repeating: "z", count: 96)] { #expect(UITestVaultKey.isValid(key), "\(key)") }
    for key in ["", ".", "..", ".a", "-a", "A", "a b", "a/b", "a_b", "é", String(repeating: "z", count: 97)] { #expect(!UITestVaultKey.isValid(key), "\(key)") }
  }
}
