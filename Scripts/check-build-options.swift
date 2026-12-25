import Foundation

let optionKeys = [
  "TUIST_DEVELOPMENT_TEAM", "TUIST_UNRESTRICTED", "TUIST_USES_NON_EXEMPT_ENCRYPTION", "TUIST_MARKETING_VERSION", "TUIST_BUILD_NUMBER", "TUIST_ACCRUE_BANK_MESSAGES",
  "TUIST_FOLIO_ONE_DRIVE_CLIENT_ID", "TUIST_FOLIO_GOOGLE_DRIVE_CLIENT_ID",
]

enum Manifest: String {
  case project
  case package
}

struct Node {
  let raw: Any?

  subscript(_ key: String) -> Node {
    Node(raw: (raw as? [String: Any])?[key])
  }

  subscript(_ index: Int) -> Node {
    guard let array = raw as? [Any], array.indices.contains(index) else { return Node(raw: nil) }
    return Node(raw: array[index])
  }

  /// Tuist encodes `Plist.Value` and `SettingValue` as `{"<case>": {"_0": <payload>}}`.
  var value: Any? {
    guard let wrapper = raw as? [String: Any], wrapper.count == 1, let (kind, payload) = wrapper.first, let inner = (payload as? [String: Any])?["_0"] else { return raw }
    switch kind {
    case "array": return (inner as? [Any])?.map { Node(raw: $0).value ?? NSNull() }
    case "dictionary": return (inner as? [String: Any])?.mapValues { Node(raw: $0).value ?? NSNull() }
    default: return inner
    }
  }
}

final class Checker {
  private(set) var failures = 0
  private var cache: [String: Node?] = [:]
  private var diagnostics: [String: String] = [:]

  func load(_ manifest: Manifest, at path: String, _ environment: [String: String] = [:]) -> Node? {
    if let node = dump(manifest, at: path, environment) { return node }
    expect(false, "\(path) \(manifest) did not load with \(environment):\n\(diagnostics[key(manifest, path, environment)] ?? "")")
    return nil
  }

  func dump(_ manifest: Manifest, at path: String, _ environment: [String: String] = [:]) -> Node? {
    let key = key(manifest, path, environment)
    if let cached = cache[key] { return cached }
    var processEnvironment = ProcessInfo.processInfo.environment
    for option in optionKeys { processEnvironment[option] = nil }
    processEnvironment.merge(environment) { $1 }

    let process = Process()
    let output = Pipe()
    let errorLog = FileManager.default.temporaryDirectory.appending(path: "check-build-options-\(UUID().uuidString).log")
    FileManager.default.createFile(atPath: errorLog.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: errorLog) }
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["tuist", "dump", manifest.rawValue, "--path", path]
    process.environment = processEnvironment
    process.standardOutput = output
    do {
      process.standardError = try FileHandle(forWritingTo: errorLog)
      try process.run()
    } catch {
      fatalError("cannot run tuist: \(error)")
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    let node = process.terminationStatus == 0 ? (try? JSONSerialization.jsonObject(with: data)).map { Node(raw: $0) } : nil
    cache[key] = node
    if node == nil {
      let errors = (try? String(contentsOf: errorLog, encoding: .utf8)) ?? ""
      diagnostics[key] = [String(decoding: data, as: UTF8.self), errors].joined(separator: "\n")
    }
    return node
  }

  private func key(_ manifest: Manifest, _ path: String, _ environment: [String: String]) -> String {
    "\(manifest) \(path) \(environment.sorted { $0.key < $1.key })"
  }

  func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
    if condition { return }
    failures += 1
    print("FAIL \(message())")
  }

  func expectEqual(_ actual: Any?, _ expected: Any?, _ label: String) {
    let same =
      switch (actual, expected) {
      case (nil, nil): true
      case (let actual?, let expected?): (actual as AnyObject).isEqual(expected)
      default: false
      }
    expect(same, "\(label): expected \(expected.map { "\($0)" } ?? "absent"), found \(actual.map { "\($0)" } ?? "absent")")
  }
}

struct App {
  let name: String
  let displayName: String
  let category: String?
  let pushes: Bool
  let accentColor: Bool
  var separatesDevelopment = true
  var multipleWindows = false
  var backgroundModes: [String]?
  /// Each after the running bundle id.
  var backgroundTasks: [String]?
}

let apps = [
  App(
    name: "NovelForge", displayName: "Novel Forge", category: "public.app-category.productivity", pushes: true, accentColor: true, backgroundModes: ["remote-notification"],
    backgroundTasks: [".job.*"]),
  App(
    name: "Accrue", displayName: "Shadow Accrue", category: "public.app-category.finance", pushes: true, accentColor: true, backgroundModes: ["remote-notification"]),
  App(name: "Reader", displayName: "Shadow Reader", category: "public.app-category.books", pushes: true, accentColor: true, backgroundModes: ["remote-notification"]),
  App(
    name: "Folio", displayName: "Shadow Folio", category: "public.app-category.productivity", pushes: true, accentColor: true, multipleWindows: true,
    backgroundModes: ["remote-notification", "fetch"], backgroundTasks: [".refresh"]),
  App(name: "Catalog", displayName: "Catalog", category: nil, pushes: false, accentColor: true, separatesDevelopment: false),
]

let iCloudEnvironmentKey = "com.apple.developer.icloud-container-environment"

/// Where a manifest sets the iCloud container environment, or any entitlement under any key (a `$(…)` one included), to Production: as an entitlement, a
/// build setting or inside an entitlements plist a setting carries (`CODE_SIGN_ENTITLEMENTS_CONTENTS`). UI tests rely on every configuration reaching only
/// CloudKit's development environment.
func productionEntitlements(in node: Node, at path: String = "", entitlement: Bool = false) -> [String] {
  if let text = node.value as? String {
    let production = text.range(of: "production", options: .caseInsensitive) != nil
    let plistValue = text.range(of: #"<string>\s*production\s*</string>"#, options: [.regularExpression, .caseInsensitive]) != nil
    let flagged =
      (entitlement && text.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("Production") == .orderedSame) || plistValue
      || (production && text.contains(iCloudEnvironmentKey))
    return flagged ? [path] : []
  }
  if let array = node.raw as? [Any] { return array.indices.flatMap { productionEntitlements(in: node[$0], at: "\(path)[\($0)]", entitlement: entitlement) } }
  guard let dictionary = node.raw as? [String: Any] else { return [] }
  return dictionary.keys.sorted().flatMap { key -> [String] in
    let child = node[key]
    let isEntitlement = entitlement || key == "entitlements" || key.hasPrefix(iCloudEnvironmentKey)
    return productionEntitlements(in: child, at: "\(path).\(key)", entitlement: isEntitlement)
  }
}

let storeBuild = ["TUIST_DEVELOPMENT_TEAM": "ABCDE12345", "TUIST_USES_NON_EXEMPT_ENCRYPTION": "false", "TUIST_MARKETING_VERSION": "1.2.3", "TUIST_BUILD_NUMBER": "42"]

let checker = Checker()

for app in apps {
  for (label, environment) in [("default", [String: String]()), ("store", storeBuild)] {
    guard let project = checker.load(.project, at: "Apps/\(app.name)", environment) else { continue }
    let target = project["targets"][0]
    let info = target["infoPlist"]["extendingDefault"]["with"]
    let base = target["settings"]["base"]
    let signed = label == "store"
    let context = "\(app.name) (\(label))"

    checker.expectEqual(info["CFBundleDisplayName"].value, "$(SHADOW_DISPLAY_NAME)", "\(context) CFBundleDisplayName")
    checker.expectEqual(info["CFBundleName"].value, "$(SHADOW_DISPLAY_NAME)", "\(context) CFBundleName")
    checker.expectEqual(info["LSApplicationCategoryType"].value, app.category, "\(context) LSApplicationCategoryType")
    checker.expectEqual(info["UIBackgroundModes"].value, app.backgroundModes.map { $0 as NSArray }, "\(context) UIBackgroundModes")
    checker.expectEqual(
      info["BGTaskSchedulerPermittedIdentifiers"].value, app.backgroundTasks.map { $0.map { "$(PRODUCT_BUNDLE_IDENTIFIER)" + $0 } as NSArray },
      "\(context) BGTaskSchedulerPermittedIdentifiers")
    let supportsScenes = (info["UIApplicationSceneManifest"].value as? [String: Any])?["UIApplicationSupportsMultipleScenes"]
    checker.expectEqual(supportsScenes, app.multipleWindows ? true : nil, "\(context) UIApplicationSupportsMultipleScenes")
    checker.expectEqual(info["ITSAppUsesNonExemptEncryption"].value, signed ? false : nil, "\(context) ITSAppUsesNonExemptEncryption")
    checker.expectEqual(base["MARKETING_VERSION"].value, signed ? "1.2.3" : "1.0.0", "\(context) MARKETING_VERSION")
    checker.expectEqual(base["CURRENT_PROJECT_VERSION"].value, signed ? "42" : "1", "\(context) CURRENT_PROJECT_VERSION")
    checker.expectEqual(base["ASSETCATALOG_COMPILER_APPICON_NAME"].value, "AppIcon", "\(context) app ASSETCATALOG_COMPILER_APPICON_NAME")
    checker.expectEqual(project["targets"][1]["settings"]["base"]["ASSETCATALOG_COMPILER_APPICON_NAME"].value, nil, "\(context) tests ASSETCATALOG_COMPILER_APPICON_NAME")
    checker.expectEqual(base["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"].value, app.accentColor ? nil : "", "\(context) ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME")

    checker.expectEqual(productionEntitlements(in: project).joined(separator: ", "), "", "\(context) entitlement set to Production")

    let pushes = signed && app.pushes
    let entitlements = target["entitlements"].value as? [String: Any]
    checker.expectEqual(entitlements?["$(SHADOW_APS_ENVIRONMENT_KEY)"], pushes ? "development" : nil, "\(context) aps-environment entitlement")
    checkUITestVariant(of: project, app: app, signed: signed, context: context)
  }
}

/// Release is the owner's `com.…` app, Debug a `dev.…` app and `UITest` a `test.…` one, each with keychain groups of its own; `UITest` names the development
/// iCloud container, never the owner's. Catalog keeps one id for Debug and Release, holding no data.
func checkUITestVariant(of project: Node, app: App, signed: Bool, context: String) {
  let suffix = ".shadow.apps.\(app.name.lowercased())"
  let owner = "com" + suffix
  let target = project["targets"][0]
  let configurations = (target["settings"]["configurations"].raw as? [Any] ?? []).map { Node(raw: $0) }
  let names = configurations.map { $0["name"]["rawValue"].raw as? String ?? "" }
  checker.expectEqual(names as NSArray, ["Debug", "UITest", "Release"] as NSArray, "\(context) app configurations")
  checker.expectEqual(target["bundleId"].raw, owner, "\(context) bundle id")
  let development = app.separatesDevelopment ? "dev" : "com"
  let expected = [
    "Debug": (id: development, cloud: development, name: app.separatesDevelopment ? "\(app.displayName) Dev" : app.displayName),
    "UITest": (id: "test", cloud: development, name: app.displayName),
    "Release": (id: "com", cloud: "com", name: app.displayName),
  ]
  for configuration in configurations {
    let name = configuration["name"]["rawValue"].raw as? String ?? ""
    guard let variant = expected[name] else { continue }
    let settings = configuration["settings"]
    checker.expectEqual(configuration["variant"].raw, name == "Release" ? "release" : "debug", "\(context) \(name) variant")
    checker.expectEqual(settings["PRODUCT_BUNDLE_IDENTIFIER"].value, variant.id == "com" ? nil : variant.id + suffix, "\(context) \(name) PRODUCT_BUNDLE_IDENTIFIER")
    checker.expectEqual(settings["SHADOW_ID_PREFIX"].value, variant.id, "\(context) \(name) SHADOW_ID_PREFIX")
    checker.expectEqual(settings["SHADOW_CLOUD_PREFIX"].value, variant.cloud, "\(context) \(name) SHADOW_CLOUD_PREFIX")
    checker.expectEqual(settings["SHADOW_DISPLAY_NAME"].value, variant.name, "\(context) \(name) SHADOW_DISPLAY_NAME")
    checker.expect(
      settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"].value as? String == (name == "Release" ? nil : "$(inherited) DEBUG"), "\(context) \(name) DEBUG condition")
  }
  checker.expectEqual(target["settings"]["base"]["PRODUCT_BUNDLE_IDENTIFIER"].value, nil, "\(context) base PRODUCT_BUNDLE_IDENTIFIER")
  let projectConfigurations = (project["settings"]["configurations"].raw as? [Any] ?? []).map { Node(raw: $0)["name"]["rawValue"].raw as? String ?? "" }
  checker.expectEqual(projectConfigurations as NSArray, ["Debug", "UITest", "Release"] as NSArray, "\(context) project configurations")

  for scheme in (project["schemes"].raw as? [Any] ?? []).map({ Node(raw: $0) }) {
    let name = scheme["name"].raw as? String ?? ""
    checker.expectEqual(scheme["testAction"]["configuration"]["rawValue"].raw, "UITest", "\(context) scheme \(name) test configuration")
    if name == app.name {
      checker.expectEqual(scheme["runAction"]["configuration"]["rawValue"].raw, "Debug", "\(context) scheme \(name) run configuration")
      checker.expectEqual(scheme["archiveAction"]["configuration"]["rawValue"].raw, "Release", "\(context) scheme \(name) archive configuration")
    }
  }

  let entitlements = target["entitlements"].value as? [String: Any]
  let containers = entitlements?["com.apple.developer.icloud-container-identifiers"] as? [String]
  let syncs = signed && app.pushes
  let expectedGroups = ["$(AppIdentifierPrefix)$(SHADOW_ID_PREFIX)\(suffix)", "$(AppIdentifierPrefix)$(SHADOW_ID_PREFIX).shadow.apps.shared"]
  let container = "iCloud.$(SHADOW_CLOUD_PREFIX)\(suffix)"
  checker.expectEqual(containers.map { $0 as NSArray }, syncs ? [container] as NSArray : nil, "\(context) iCloud container")
  let signedWith = target["infoPlist"]["extendingDefault"]["with"]["ShadowCapabilities"].value as? [String: Any]
  checker.expectEqual(signedWith?["CloudKitContainer"], syncs ? container : nil, "\(context) ShadowCapabilities.CloudKitContainer")
  checker.expectEqual(signedWith?["SharedKeychainGroup"], syncs ? expectedGroups[1] : nil, "\(context) ShadowCapabilities.SharedKeychainGroup")
  let groups = entitlements?["keychain-access-groups"] as? [String]
  checker.expectEqual(groups.map { $0 as NSArray }, syncs ? expectedGroups as NSArray : nil, "\(context) keychain groups following the variant")
}

let productionSample = Node(raw: [
  "entitlements": ["dictionary": ["_0": [iCloudEnvironmentKey: ["string": ["_0": "Production"]], "$(SHADOW_ENVIRONMENT_KEY)": ["string": ["_0": "production"]]]]],
  "settings": ["configurations": [["settings": ["CODE_SIGN_ENTITLEMENTS_CONTENTS": "<key>$(SHADOW_X)</key><string>Production</string>"]]]],
])
checker.expectEqual(productionEntitlements(in: productionSample).count, 3, "the Production entitlement check finding every kind of setting")
let developmentSample = Node(raw: [
  "entitlements": ["dictionary": ["_0": [iCloudEnvironmentKey: ["string": ["_0": "Development"]], "aps-environment": ["string": ["_0": "development"]]]]],
  "settings": ["base": ["CONFIGURATION_NAME": "Production"]],
])
checker.expectEqual(productionEntitlements(in: developmentSample).count, 0, "the Production entitlement check passing Development and non-entitlements")

/// UI-test targets are found in each project: a `*MacUITests` target runs on the Mac, every other one on the app's iPhone and iPad destinations.
for app in apps {
  for (label, environment) in [("default", [String: String]()), ("store", storeBuild)] {
    guard let project = checker.load(.project, at: "Apps/\(app.name)", environment) else { continue }
    let targets = (project["targets"].raw as? [Any] ?? []).map { Node(raw: $0) }
    let schemes = (project["schemes"].raw as? [Any] ?? []).map { Node(raw: $0) }
    let appDestinations = Set(targets.first?["destinations"].raw as? [String] ?? [])
    for target in targets where target["product"].raw as? String == "ui_tests" {
      let name = target["name"].raw as? String ?? ""
      let context = "\(name) (\(label))"
      let isMac = name.hasSuffix("MacUITests")
      let dependencies = (target["dependencies"].raw as? [Any] ?? []).compactMap { Node(raw: $0)["external"]["name"].raw as? String }
      let destinations = isMac ? ["mac"] : appDestinations.intersection(["iPhone", "iPad"])
      checker.expect(dependencies.contains("ShadowUITesting"), "\(context) does not link ShadowUITesting")
      checker.expectEqual(Set(target["destinations"].raw as? [String] ?? []) as NSSet, destinations as NSSet, "\(context) destinations")
      let identity: String? = isMac ? (label == "default" ? "-" : "Apple Development") : nil
      checker.expectEqual(target["settings"]["base"]["CODE_SIGN_IDENTITY"].value, identity, "\(context) CODE_SIGN_IDENTITY")
      let tags = target["metadata"]["tags"].raw as? [String] ?? []
      checker.expect(tags.contains("mac-ui-tests") == isMac, "\(context) tag mac-ui-tests, which CI's iOS job skips: expected \(isMac), found \(tags)")
      checker.expectEqual(target["settings"]["base"]["ENABLE_HARDENED_RUNTIME"].value, isMac ? "NO" : "YES", "\(context) ENABLE_HARDENED_RUNTIME")
      let scheme = schemes.first { $0["name"].raw as? String == name }
      checker.expectEqual(scheme?["testAction"]["testPlans"][0]["path"]["_0"]["pathString"].raw, "\(name).xctestplan", "\(context) scheme test plan")
      if label == "default" { checkTestPlan(app: app.name, target: name, isMac: isMac) }
    }
  }
}

func checkTestPlan(app: String, target name: String, isMac: Bool) {
  let path = "Apps/\(app)/\(name).xctestplan"
  guard let data = FileManager.default.contents(atPath: path), let plan = (try? JSONSerialization.jsonObject(with: data)).map({ Node(raw: $0) }) else {
    checker.expect(false, "\(path) is missing or not JSON")
    return
  }
  let options = plan["defaultOptions"]
  checker.expectEqual(plan["testTargets"][0]["target"]["name"].raw, name, "\(path) test target")
  checker.expectEqual(plan["testTargets"][0]["target"]["containerPath"].raw, "container:\(app).xcodeproj", "\(path) container")
  checker.expectEqual(options["preferredScreenCaptureFormat"].raw, isMac ? "screenshots" : "screenRecording", "\(path) preferredScreenCaptureFormat")
  // XCTest's own Mac screenshots (automatic and on failure) take every display, the owner's desktop with them; flows attach window-only shots.
  let screenLifetime = isMac ? "keepNever" : "keepAlways"
  checker.expectEqual(options["uiTestingScreenshotsLifetime"].raw, screenLifetime, "\(path) uiTestingScreenshotsLifetime")
  checker.expectEqual(options["systemAttachmentLifetime"].raw, screenLifetime, "\(path) systemAttachmentLifetime")
  checker.expectEqual(options["userAttachmentLifetime"].raw, "keepAlways", "\(path) userAttachmentLifetime")
  checker.expectEqual(options["language"].raw, "en", "\(path) language")
  checker.expectEqual(options["region"].raw, "US", "\(path) region")
}

if let novelForge = checker.load(.project, at: "Apps/NovelForge", ["TUIST_USES_NON_EXEMPT_ENCRYPTION": "true"]) {
  let encryption = novelForge["targets"][0]["infoPlist"]["extendingDefault"]["with"]["ITSAppUsesNonExemptEncryption"].value
  checker.expectEqual(encryption, true, "TUIST_USES_NON_EXEMPT_ENCRYPTION=true")
}

for (label, environment) in [("unset", [String: String]()), ("0", ["TUIST_UNRESTRICTED": "0"]), ("1", ["TUIST_UNRESTRICTED": "1"])] {
  guard let package = checker.load(.package, at: "Tuist", environment) else { continue }
  let targets = package["targetSettings"].raw as? [String: Any] ?? [:]
  checker.expect(!targets.isEmpty, "Tuist/Package.swift has no target settings")
  let configurations = (package["baseSettings"]["configurations"].raw as? [Any] ?? []).map { Node(raw: $0) }
  let variants = configurations.map { "\($0["name"]["rawValue"].raw as? String ?? ""):\($0["variant"].raw as? String ?? "")" }
  checker.expectEqual(variants as NSArray, ["Debug:debug", "UITest:debug", "Release:release"] as NSArray, "Tuist/Package.swift configurations, which the apps' must match")
  for name in targets.keys.sorted() {
    let conditions = package["targetSettings"][name]["base"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"].value
    let expected: [String]? = label == "1" && name == "NovelForgeCore" ? ["$(inherited)", "SHADOW_UNRESTRICTED"] : nil
    checker.expectEqual(conditions, expected, "\(name) (TUIST_UNRESTRICTED \(label)) SWIFT_ACTIVE_COMPILATION_CONDITIONS")
  }
}

for app in ["Accrue", "NovelForge", "Reader", "Folio", "Catalog"] {
  for value in ["", "0", "1"] {
    let environment = value.isEmpty ? [:] : ["TUIST_ACCRUE_BANK_MESSAGES": value]
    guard let project = checker.load(.project, at: "Apps/\(app)", environment) else { continue }
    let configurations = (project["targets"][0]["settings"]["configurations"].raw as? [Any] ?? []).map { Node(raw: $0) }
    checker.expectEqual(configurations.count, 3, "\(app) app configurations")
    for configuration in configurations {
      let name = configuration["name"]["rawValue"].raw as? String
      let conditions = configuration["settings"]["SWIFT_ACTIVE_COMPILATION_CONDITIONS"].value as? String ?? ""
      let hasPilot = conditions.split(separator: " ").contains("SHADOW_ACCRUE_BANK_MESSAGES")
      checker.expectEqual(hasPilot, value == "1" && app == "Accrue" && name != "UITest", "\(app) \(name ?? "") bank message pilot (\(value))")
    }
  }
}

for (label, environment, expected) in [
  ("unset", [String: String](), nil as [String: String]?),
  ("OneDrive only", ["TUIST_FOLIO_ONE_DRIVE_CLIENT_ID": "11111111-2222-3333-4444-555555555555"], ["OneDrive": "11111111-2222-3333-4444-555555555555"]),
  ("Google Drive only", ["TUIST_FOLIO_GOOGLE_DRIVE_CLIENT_ID": "1-a.apps.googleusercontent.com"], ["GoogleDrive": "1-a.apps.googleusercontent.com"]),
] {
  guard let folio = checker.load(.project, at: "Apps/Folio", environment) else { continue }
  let clients = folio["targets"][0]["infoPlist"]["extendingDefault"]["with"]["ShadowCloudClients"].value as? [String: String]
  checker.expect(clients == expected, "Folio ShadowCloudClients (\(label)): expected \(expected ?? [:]), found \(clients ?? [:])")
}

let malformed: [(Manifest, String, [String: String])] = [
  (.package, "Tuist", ["TUIST_UNRESTRICTED": "yes"]),
  (.project, "Apps/Accrue", ["TUIST_ACCRUE_BANK_MESSAGES": "yes"]),
  (.project, "Apps/NovelForge", ["TUIST_USES_NON_EXEMPT_ENCRYPTION": "YES"]),
  (.project, "Apps/NovelForge", ["TUIST_MARKETING_VERSION": "1.2.3.4"]),
  (.project, "Apps/NovelForge", ["TUIST_MARKETING_VERSION": "1..2"]),
  (.project, "Apps/NovelForge", ["TUIST_MARKETING_VERSION": "v1"]),
  (.project, "Apps/NovelForge", ["TUIST_BUILD_NUMBER": "1a"]),
  (.project, "Apps/Folio", ["TUIST_FOLIO_ONE_DRIVE_CLIENT_ID": "not/an_id"]),
]
for (manifest, path, environment) in malformed {
  checker.expect(checker.dump(manifest, at: path, environment) == nil, "\(path) loaded with \(environment) instead of stopping generation")
}

if checker.failures > 0 {
  print("\(checker.failures) build option check(s) failed")
  exit(1)
}
print("Build options: every check passed")
