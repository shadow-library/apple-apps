import ProjectDescription

extension SettingsDictionary {
  static let shadowBase: SettingsDictionary = [
    "SWIFT_VERSION": "6.0",
    "SWIFT_APPROACHABLE_CONCURRENCY": "YES",
    "SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY": "YES",
    "SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "ENABLE_MODULE_VERIFIER": "YES",
    "DEAD_CODE_STRIPPING": "YES",
    "DEVELOPMENT_TEAM": .string(Organization.developmentTeam),
    "CODE_SIGN_STYLE": "Automatic",
  ]

  static let shadowApp: SettingsDictionary = shadowBase.merging([
    "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
    "MARKETING_VERSION": .string(BuildEnvironment.marketingVersion),
    "CURRENT_PROJECT_VERSION": .string(BuildEnvironment.buildNumber),
    "ENABLE_HARDENED_RUNTIME": "YES",
    "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "YES",
  ]) { $1 }

  /// A Mac test bundle can be signed to run locally (ad hoc) without a team, which an iOS one cannot; Tuist writes that identity on every Mac-only target, so a
  /// team's identity is named, or macOS's automation and Accessibility grants would not survive a rebuild. Its runner is never shipped, and the hardened
  /// runtime would ignore the `DYLD_FRAMEWORK_PATH` Xcode launches it with.
  static let shadowMacUITests: SettingsDictionary = shadowApp.merging([
    "ENABLE_HARDENED_RUNTIME": "NO",
    "CODE_SIGN_IDENTITY": .string(Organization.developmentTeam.isEmpty ? "-" : "Apple Development"),
  ]) { $1 }

  static func shadowAppBundle(accentColor: Bool) -> SettingsDictionary {
    var settings = shadowApp.merging(["ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon"]) { $1 }
    if !accentColor { settings["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"] = "" }
    return settings
  }

  /// `SHADOW_UNRESTRICTED` compiles unrestricted writing into NovelForgeCore, whose `UnrestrictedWriting.isAvailable` is the only reader.
  public static let novelForgeCore: SettingsDictionary =
    BuildEnvironment.unrestricted ? ["SWIFT_ACTIVE_COMPILATION_CONDITIONS": ["$(inherited)", "SHADOW_UNRESTRICTED"]] : [:]

  /// A framework outside a test bundle finds XCTest only on the testing search paths.
  public static let uiTesting: SettingsDictionary = ["ENABLE_TESTING_SEARCH_PATHS": "YES"]
}

extension ConfigurationName {
  /// Debug under the app's `test.…` id, so a UI test or a hosted unit test never shares the container, defaults or keychain groups of another build.
  public static let uiTest: ConfigurationName = "UITest"
}

/// What each configuration changes in an app target. Release is the owner's app, Debug a separate `dev.…` app and `UITest` a separate `test.…` one.
struct AppVariants {
  var debug: SettingsDictionary = [:]
  var uiTest: SettingsDictionary = [:]
  var release: SettingsDictionary = [:]

  static let none = AppVariants()

  /// `SHADOW_ID_PREFIX` leads the keychain groups and `SHADOW_CLOUD_PREFIX` the iCloud container. `UITest` has no container of its own and names the
  /// development one, never the owner's.
  static func app(bundleId: String, displayName: String, separatesDevelopment: Bool) -> AppVariants {
    func settings(idPrefix: String, cloudPrefix: String, displayName: String) -> SettingsDictionary {
      var settings: SettingsDictionary = [
        "SHADOW_ID_PREFIX": .string(idPrefix), "SHADOW_CLOUD_PREFIX": .string(cloudPrefix), "SHADOW_DISPLAY_NAME": .string(displayName),
      ]
      if idPrefix != Organization.releaseIdPrefix {
        settings["PRODUCT_BUNDLE_IDENTIFIER"] = .string(idPrefix + bundleId.dropFirst(Organization.releaseIdPrefix.count))
      }
      return settings
    }
    var release = settings(idPrefix: Organization.releaseIdPrefix, cloudPrefix: Organization.releaseIdPrefix, displayName: displayName)
    let development = settings(idPrefix: Organization.debugIdPrefix, cloudPrefix: Organization.debugIdPrefix, displayName: "\(displayName) Dev")
    var debug = separatesDevelopment ? development : release
    if bundleId == "\(Organization.appBundleIdPrefix).accrue", BuildEnvironment.accrueBankMessages {
      release["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "$(inherited) SHADOW_ACCRUE_BANK_MESSAGES"
      debug["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "$(inherited) DEBUG SHADOW_ACCRUE_BANK_MESSAGES"
    }
    return AppVariants(
      debug: debug,
      uiTest: settings(
        idPrefix: Organization.uiTestIdPrefix, cloudPrefix: separatesDevelopment ? Organization.debugIdPrefix : Organization.releaseIdPrefix, displayName: displayName),
      release: release)
  }
}

extension Settings {
  static func shadow(_ base: SettingsDictionary, capabilities: AppCapabilities? = nil, variants: AppVariants = .none) -> Settings {
    .settings(base: base.merging(capabilities?.settings ?? [:]) { $1 }, configurations: shadowConfigurations(variants: variants))
  }

  /// Every project, the package projects included, has the same configurations: a scheme building one a project lacks would build that project in its
  /// default configuration, Release, which compiles out every `#if DEBUG` UI-test path.
  public static let shadowPackages: Settings = .settings(configurations: shadowConfigurations(debug: [:], release: [:]))

  private static func shadowConfigurations(
    debug: SettingsDictionary = ["SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) DEBUG"], release: SettingsDictionary = ["SWIFT_COMPILATION_MODE": "wholemodule"],
    variants: AppVariants = .none
  ) -> [Configuration] {
    [
      .debug(name: .debug, settings: debug.merging(variants.debug) { $1 }),
      .debug(name: .uiTest, settings: debug.merging(variants.uiTest) { $1 }),
      .release(name: .release, settings: release.merging(variants.release) { $1 }),
    ]
  }
}
