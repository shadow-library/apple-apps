import ProjectDescription

extension Project {
  /// Every app in the monorepo is built through this so build settings, signing and test layout stay uniform.
  public static func app(
    name: String,
    displayName: String? = nil,
    platform: AppPlatform,
    bundleIdSuffix: String? = nil,
    category: AppCategory? = nil,
    dependencies: [TargetDependency] = [],
    testDependencies: [TargetDependency] = [],
    includesUITests: Bool = false,
    macUITests: Bool = false,
    uiTestSharedSources: [String] = ["Sources/**/*AccessibilityID.swift"],
    accentColor: Bool = false,
    separatesDevelopment: Bool = true,
    multipleWindows: Bool = false,
    infoPlist: [String: Plist.Value] = [:],
    capabilities: [AppCapability] = []
  ) -> Project {
    let bundleId = "\(Organization.appBundleIdPrefix).\(bundleIdSuffix ?? name.lowercased())"
    let resolved = AppCapabilities(capabilities, bundleId: bundleId, platform: platform)
    let holdsData = capabilities.contains { capability in
      switch capability {
      case .iCloud, .keychainSharing: true
      default: false
      }
    }
    precondition(separatesDevelopment || !holdsData, "an app with iCloud or shared keychain data keeps Debug apart from Release")
    precondition(capabilities.allSatisfy { if case .iCloud(let container) = $0 { container == nil } else { true } }, "a named container would be shared by every configuration")
    var defaultInfoPlist: [String: Plist.Value] = [
      "CFBundleDisplayName": "$(SHADOW_DISPLAY_NAME)",
      "CFBundleName": "$(SHADOW_DISPLAY_NAME)",
      "CFBundleShortVersionString": "$(MARKETING_VERSION)",
      "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
      "UILaunchScreen": [:],
    ]
    if let category { defaultInfoPlist["LSApplicationCategoryType"] = .string(category.rawValue) }
    if let encryption = BuildEnvironment.usesNonExemptEncryption { defaultInfoPlist["ITSAppUsesNonExemptEncryption"] = .boolean(encryption) }
    // Without it an iPad never gives the app a second window, and `supportsMultipleWindows` is false.
    if multipleWindows { defaultInfoPlist["UIApplicationSceneManifest"] = ["UIApplicationSupportsMultipleScenes": true] }
    defaultInfoPlist.merge(resolved.infoPlist) { $1 }

    let app: Target = .target(
      name: name,
      destinations: platform.destinations,
      product: .app,
      bundleId: bundleId,
      deploymentTargets: platform.deploymentTargets,
      infoPlist: .extendingDefault(with: defaultInfoPlist.merging(infoPlist) { $1 }),
      buildableFolders: ["Sources", "Resources"],
      entitlements: resolved.entitlements,
      dependencies: dependencies,
      settings: .shadow(
        .shadowAppBundle(accentColor: accentColor), capabilities: resolved,
        variants: .app(bundleId: bundleId, displayName: displayName ?? name, separatesDevelopment: separatesDevelopment))
    )

    let tests: Target = .target(
      name: "\(name)Tests",
      destinations: platform.destinations,
      product: .unitTests,
      bundleId: "\(bundleId).tests",
      deploymentTargets: platform.deploymentTargets,
      infoPlist: .default,
      buildableFolders: ["Tests"],
      dependencies: [.target(name: name)] + testDependencies,
      settings: .shadow(.shadowApp)
    )

    precondition(!macUITests || platform.destinations.contains(.mac), "macUITests needs an app with a Mac destination")
    let uiTestDestinations = platform.destinations.intersection([.iPhone, .iPad])
    var uiTestKinds: [UITestKind] = []
    if includesUITests, !uiTestDestinations.isEmpty {
      uiTestKinds.append(
        UITestKind(
          name: "\(name)UITests", bundleId: "\(bundleId).uitests", destinations: uiTestDestinations, deploymentTargets: .iOS(Organization.minimumOSVersion), settings: .shadowApp,
          tags: []))
    }
    if macUITests {
      uiTestKinds.append(
        UITestKind(
          name: "\(name)MacUITests", bundleId: "\(bundleId).macuitests", destinations: [.mac], deploymentTargets: .macOS(Organization.minimumOSVersion),
          settings: .shadowMacUITests,
          tags: [UITestKind.macTag]))
    }

    let uiTests = uiTestKinds.map { $0.target(testing: name, sharedSources: uiTestSharedSources) }
    let uiTestSchemes = uiTestKinds.map { $0.scheme(testing: name) }

    return Project(
      name: name,
      organizationName: Organization.name,
      options: .options(automaticSchemesOptions: .disabled),
      settings: .shadow(.shadowBase),
      targets: [app, tests] + uiTests,
      schemes: [
        .scheme(
          name: name,
          buildAction: .buildAction(targets: [.target(name)]),
          // A hosted test launches the app it tests, whose launch work (cleanup of leftovers, defaults) must reach the variant's container, not the owner's.
          testAction: .targets([.testableTarget(target: .target("\(name)Tests"))], configuration: .uiTest),
          runAction: .runAction(configuration: .debug, executable: .target(name)),
          archiveAction: .archiveAction(configuration: .release),
          profileAction: .profileAction(configuration: .release, executable: .target(name)),
          analyzeAction: .analyzeAction(configuration: .debug)
        )
      ] + uiTestSchemes
    )
  }
}

/// A UI-test target, its scheme and its test plan share one name: the runner addresses tests as `-only-testing:<scheme>/<suite>`.
private struct UITestKind {
  /// The workspace scheme lists every test target, so CI's iOS job skips the Mac runners with `tuist test --skip-test-targets tag:mac-ui-tests`.
  static let macTag = "mac-ui-tests"

  let name: String
  let bundleId: String
  let destinations: Destinations
  let deploymentTargets: DeploymentTargets
  let settings: SettingsDictionary
  let tags: [String]

  func target(testing app: String, sharedSources: [String]) -> Target {
    .target(
      name: name,
      destinations: destinations,
      product: .uiTests,
      bundleId: bundleId,
      deploymentTargets: deploymentTargets,
      infoPlist: .default,
      sources: .sourceFilesList(globs: sharedSources),
      buildableFolders: ["UITests"],
      dependencies: [.target(name: app), .shared(.uiTesting)],
      settings: .shadow(settings),
      metadata: .metadata(tags: tags)
    )
  }

  /// The plan is committed beside Project.swift because Tuist's generated plans cannot keep screenshots and video for passing tests.
  func scheme(testing app: String) -> Scheme {
    .scheme(
      name: name,
      buildAction: .buildAction(targets: [.target(app)]),
      testAction: .testPlans([.relativeToManifest("\(name).xctestplan")], configuration: .uiTest)
    )
  }
}
