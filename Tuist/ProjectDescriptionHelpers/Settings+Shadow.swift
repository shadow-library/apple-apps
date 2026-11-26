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

extension Settings {
  static func shadow(_ base: SettingsDictionary, capabilities: AppCapabilities? = nil) -> Settings {
    .settings(
      base: base.merging(capabilities?.settings ?? [:]) { $1 },
      configurations: [
        .debug(name: .debug, settings: ["SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) DEBUG"]),
        .release(name: .release, settings: ["SWIFT_COMPILATION_MODE": "wholemodule"]),
      ]
    )
  }
}
