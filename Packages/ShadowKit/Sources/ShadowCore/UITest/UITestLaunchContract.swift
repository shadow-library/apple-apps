import Foundation

public struct UITestLaunchOptions: Sendable, Equatable {
  public static let flag = "-ShadowUITest"
  public static let flagValue = "YES"
  public static let zonePrefix = "uitest-"

  public enum ClockMode: String, Sendable, CaseIterable {
    case frozen
    /// Advances from the fixed instant at launch.
    case running
  }

  public enum Clock: Sendable, Equatable {
    case system
    case fixed(Date, ClockMode)
  }

  public enum Vault: String, Sendable, CaseIterable {
    case memory
    /// A temporary directory wiped on the first launch of its run id and vault key, and kept across relaunches with the same two.
    case disk
  }

  public enum Sync: Sendable, Equatable {
    case inert
    case cloudKit(zone: String)
    case cloudKitPaused(zone: String)

    public var zone: String? {
      switch self {
      case .inert: nil
      case .cloudKit(let zone), .cloudKitPaused(let zone): zone
      }
    }
  }

  public enum Appearance: String, Sendable, CaseIterable {
    case light
    case dark
  }

  public enum Animations: String, Sendable, CaseIterable {
    case on
    case off
  }

  public let scenario: String?
  public let clock: Clock
  public let timeZone: TimeZone?
  public let vault: Vault
  public let runID: String?
  /// Names one of a run's disk vaults, so flows of one run each open their own; nil is the run's single vault.
  public let vaultKey: String?
  public let sync: Sync
  public let appearance: Appearance?
  public let animations: Animations

  public init(
    scenario: String? = nil, clock: Clock = .system, timeZone: TimeZone? = nil, vault: Vault = .memory, runID: String? = nil, vaultKey: String? = nil,
    sync: Sync = .inert, appearance: Appearance? = nil, animations: Animations = .off
  ) throws(UITestLaunchError) {
    if let scenario, !UITestName.isValid(scenario) { throw .invalidValue(flag: Flag.scenario.rawValue, value: scenario) }
    if case .fixed(let now, _) = clock, Self.instant(from: Self.text(of: now)) != now { throw .invalidValue(flag: Flag.now.rawValue, value: Self.text(of: now)) }
    if let timeZone, !Self.isIANA(timeZone.identifier) { throw .invalidValue(flag: Flag.timeZone.rawValue, value: timeZone.identifier) }
    if let runID, !UITestName.isValid(runID) { throw .invalidValue(flag: Flag.runID.rawValue, value: runID) }
    if let vaultKey, !UITestVaultKey.isValid(vaultKey) { throw .invalidValue(flag: Flag.vaultKey.rawValue, value: vaultKey) }
    if let zone = sync.zone { try Self.validate(zone: zone) }
    if sync != .inert, runID == nil { throw .cloudKitWithoutRunID }
    if vault == .disk, runID == nil { throw .diskVaultWithoutRunID }
    if vaultKey != nil, vault != .disk { throw .vaultKeyWithoutDiskVault }
    self.scenario = scenario
    self.clock = clock
    self.timeZone = timeZone
    self.vault = vault
    self.runID = runID
    self.vaultKey = vaultKey
    self.sync = sync
    self.appearance = appearance
    self.animations = animations
  }

  /// Arguments other than `-ShadowUITest*` are ignored; an unknown `-ShadowUITest*` flag is refused.
  public init(arguments: [String]) throws(UITestLaunchError) {
    let values = try Self.flagValues(in: arguments)
    let mode = try values[.clock].map { value throws(UITestLaunchError) in try Self.parse(ClockMode.self, value, for: .clock) }
    let clock: Clock
    switch values[.now] {
    case nil:
      guard mode == nil else { throw .clockWithoutNow }
      clock = .system
    case let text?:
      guard let now = Self.instant(from: text) else { throw .invalidValue(flag: Flag.now.rawValue, value: text) }
      clock = .fixed(now, mode ?? .frozen)
    }
    let timeZone = try values[.timeZone].map { identifier throws(UITestLaunchError) in
      guard Self.isIANA(identifier), let zone = TimeZone(identifier: identifier) else { throw .invalidValue(flag: Flag.timeZone.rawValue, value: identifier) }
      return zone
    }
    try self.init(
      scenario: values[.scenario],
      clock: clock,
      timeZone: timeZone,
      vault: try values[.vault].map { value throws(UITestLaunchError) in try Self.parse(Vault.self, value, for: .vault) } ?? .memory,
      runID: values[.runID],
      vaultKey: values[.vaultKey],
      sync: try Self.sync(mode: values[.sync], zone: values[.zone]),
      appearance: try values[.appearance].map { value throws(UITestLaunchError) in try Self.parse(Appearance.self, value, for: .appearance) },
      animations: try values[.animations].map { value throws(UITestLaunchError) in try Self.parse(Animations.self, value, for: .animations) } ?? .off
    )
  }

  public static func isRequested(by arguments: [String]) -> Bool { arguments.contains(flag) }

  /// AppKit reads the token after a flag as its value, so a bare flag turns the next flag's value into a file to open and no window appears.
  public var arguments: [String] {
    var arguments = [Flag.base.rawValue, Self.flagValue]
    if let scenario { arguments += [Flag.scenario.rawValue, scenario] }
    if case .fixed(let now, let mode) = clock { arguments += [Flag.now.rawValue, Self.text(of: now), Flag.clock.rawValue, mode.rawValue] }
    if let timeZone { arguments += [Flag.timeZone.rawValue, timeZone.identifier] }
    arguments += [Flag.vault.rawValue, vault.rawValue]
    if let runID { arguments += [Flag.runID.rawValue, runID] }
    if let vaultKey { arguments += [Flag.vaultKey.rawValue, vaultKey] }
    arguments += [Flag.sync.rawValue, Self.syncText(sync)]
    if let zone = sync.zone { arguments += [Flag.zone.rawValue, zone] }
    if let appearance { arguments += [Flag.appearance.rawValue, appearance.rawValue] }
    arguments += [Flag.animations.rawValue, animations.rawValue]
    return arguments
  }

  private enum Flag: String, CaseIterable {
    case base = "-ShadowUITest"
    case scenario = "-ShadowUITestScenario"
    case now = "-ShadowUITestNow"
    case clock = "-ShadowUITestClock"
    case timeZone = "-ShadowUITestTimeZone"
    case vault = "-ShadowUITestVault"
    case runID = "-ShadowUITestRunID"
    case vaultKey = "-ShadowUITestVaultKey"
    case sync = "-ShadowUITestSync"
    case zone = "-ShadowUITestZone"
    case appearance = "-ShadowUITestAppearance"
    case animations = "-ShadowUITestAnimations"
  }

  private static let syncInert = "inert"
  private static let syncCloudKit = "cloudkit"
  private static let syncCloudKitPaused = "cloudkit-paused"

  private static func flagValues(in arguments: [String]) throws(UITestLaunchError) -> [Flag: String] {
    var values: [Flag: String] = [:]
    var requested = false
    var index = arguments.startIndex
    while index < arguments.endIndex {
      let argument = arguments[index]
      index += 1
      guard argument.hasPrefix(Flag.base.rawValue) else { continue }
      guard let flag = Flag(rawValue: argument) else { throw .unknownFlag(argument) }
      if flag == .base {
        guard !requested else { throw .duplicateFlag(argument) }
        requested = true
        continue
      }
      guard values[flag] == nil else { throw .duplicateFlag(argument) }
      guard index < arguments.endIndex, !arguments[index].hasPrefix(Flag.base.rawValue) else { throw .missingValue(flag: argument) }
      values[flag] = arguments[index]
      index += 1
    }
    guard requested else { throw .notRequested }
    return values
  }

  private static func parse<Value: RawRepresentable<String>>(_ type: Value.Type, _ text: String, for flag: Flag) throws(UITestLaunchError) -> Value {
    guard let value = Value(rawValue: text) else { throw .invalidValue(flag: flag.rawValue, value: text) }
    return value
  }

  private static func sync(mode: String?, zone: String?) throws(UITestLaunchError) -> Sync {
    switch mode ?? syncInert {
    case syncInert:
      guard zone == nil else { throw .zoneWithoutCloudKit }
      return .inert
    case syncCloudKit:
      guard let zone else { throw .cloudKitWithoutZone }
      return .cloudKit(zone: zone)
    case syncCloudKitPaused:
      guard let zone else { throw .cloudKitWithoutZone }
      return .cloudKitPaused(zone: zone)
    case let other:
      throw .invalidValue(flag: Flag.sync.rawValue, value: other)
    }
  }

  private static func syncText(_ sync: Sync) -> String {
    switch sync {
    case .inert: syncInert
    case .cloudKit: syncCloudKit
    case .cloudKitPaused: syncCloudKitPaused
    }
  }

  private static func validate(zone: String) throws(UITestLaunchError) {
    guard zone.hasPrefix(zonePrefix) else { throw .zoneOutsideUITest(zone) }
    let suffix = zone.dropFirst(zonePrefix.count)
    let allowed = (1...64).contains(suffix.unicodeScalars.count) && suffix.unicodeScalars.allSatisfy(UITestName.isAllowed)
    guard allowed else { throw .invalidValue(flag: Flag.zone.rawValue, value: zone) }
  }

  private static let instantStyle = Date.ISO8601FormatStyle()

  private static func text(of instant: Date) -> String { instantStyle.format(instant) }

  /// Foundation's parser is lenient (offsets, fractions, day overflow), so only text it formats back identically counts.
  private static func instant(from text: String) -> Date? {
    guard let instant = try? instantStyle.parse(text), instantStyle.format(instant) == text else { return nil }
    return instant
  }

  /// `knownTimeZoneIdentifiers` leaves out `UTC` and the IANA aliases, so an `Area/Location` Foundation resolves counts too; offsets such as `GMT+0100` do not.
  private static func isIANA(_ identifier: String) -> Bool {
    if identifier == "UTC" || TimeZone.knownTimeZoneIdentifiers.contains(identifier) { return true }
    return identifier.contains("/") && TimeZone(identifier: identifier)?.identifier == identifier
  }
}

/// A disk vault's key within its run, such as a flow id: 1 to 96 of `a-z`, `0-9`, `.` and `-`, starting with a letter or a digit, so it cannot read as a flag
/// or name a hidden or parent directory.
public enum UITestVaultKey {
  public static let maximumLength = 96

  public static func isValid(_ key: String) -> Bool {
    let scalars = key.unicodeScalars
    guard (1...maximumLength).contains(scalars.count), let first = scalars.first, UITestName.isAllowed(first), first != "-" else { return false }
    return scalars.allSatisfy { UITestName.isAllowed($0) || $0 == "." }
  }
}

/// A scenario, run id or marker name: 1 to 40 of `a-z`, `0-9` and `-`, never starting with `-`, so it cannot read as a flag.
public enum UITestName {
  public static let maximumLength = 40

  public static func isValid(_ name: String) -> Bool {
    let scalars = name.unicodeScalars
    guard (1...maximumLength).contains(scalars.count), scalars.first != "-" else { return false }
    return scalars.allSatisfy(isAllowed)
  }

  static func isAllowed(_ scalar: Unicode.Scalar) -> Bool { ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-" }
}

public enum UITestLaunchError: ShadowError, Equatable {
  case notRequested
  case unknownFlag(String)
  case duplicateFlag(String)
  case missingValue(flag: String)
  case invalidValue(flag: String, value: String)
  case clockWithoutNow
  case zoneOutsideUITest(String)
  case zoneWithoutCloudKit
  case cloudKitWithoutZone
  case cloudKitWithoutRunID
  case diskVaultWithoutRunID
  case vaultKeyWithoutDiskVault
  case notUITestBundle(String?)
  case uiTestBundleOutsideUITest(String)
  case ownerAppHostingTests(String)

  public var code: String {
    switch self {
    case .notRequested: "uitest-launch.not-requested"
    case .unknownFlag: "uitest-launch.unknown-flag"
    case .duplicateFlag: "uitest-launch.duplicate-flag"
    case .missingValue: "uitest-launch.missing-value"
    case .invalidValue: "uitest-launch.invalid-value"
    case .clockWithoutNow: "uitest-launch.clock-without-now"
    case .zoneOutsideUITest: "uitest-launch.zone-outside-uitest"
    case .zoneWithoutCloudKit: "uitest-launch.zone-without-cloudkit"
    case .cloudKitWithoutZone: "uitest-launch.cloudkit-without-zone"
    case .cloudKitWithoutRunID: "uitest-launch.cloudkit-without-run-id"
    case .diskVaultWithoutRunID: "uitest-launch.disk-vault-without-run-id"
    case .vaultKeyWithoutDiskVault: "uitest-launch.vault-key-without-disk-vault"
    case .notUITestBundle: "uitest-launch.not-uitest-bundle"
    case .uiTestBundleOutsideUITest: "uitest-launch.uitest-bundle-outside-uitest"
    case .ownerAppHostingTests: "uitest-launch.owner-app-hosting-tests"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .notRequested: "The arguments do not ask for UI-test mode (\(UITestLaunchOptions.flag))."
    case .unknownFlag(let flag): "\(flag) is not a UI-test launch flag."
    case .duplicateFlag(let flag): "\(flag) is given more than once."
    case .missingValue(let flag): "\(flag) needs a value."
    case .invalidValue(let flag, let value): "“\(value)” is not a valid value for \(flag)."
    case .clockWithoutNow: "-ShadowUITestClock needs -ShadowUITestNow."
    case .zoneOutsideUITest(let zone): "The zone “\(zone)” does not start with \(UITestLaunchOptions.zonePrefix), so a UI test may not open it."
    case .zoneWithoutCloudKit: "-ShadowUITestZone is given while sync is inert."
    case .cloudKitWithoutZone: "CloudKit sync needs -ShadowUITestZone."
    case .cloudKitWithoutRunID: "CloudKit sync needs -ShadowUITestRunID."
    case .diskVaultWithoutRunID: "A disk vault needs -ShadowUITestRunID to know the run's first launch."
    case .vaultKeyWithoutDiskVault: "-ShadowUITestVaultKey names a disk vault, so it needs -ShadowUITestVault disk."
    case .notUITestBundle(let bundleIdentifier):
      "UI tests run only the app's \(UITestBundle.prefix)* variant (the UITest configuration), not “\(bundleIdentifier ?? "an app without a bundle id")”."
    case .uiTestBundleOutsideUITest(let bundleIdentifier):
      "“\(bundleIdentifier)” runs only for a UI test (\(UITestLaunchOptions.flag)) or as a test host."
    case .ownerAppHostingTests(let bundleIdentifier):
      "Tests are hosted by the owner's app “\(bundleIdentifier)”; run them in the UITest configuration, whose app runs as its \(UITestBundle.prefix)* variant."
    }
  }
}
