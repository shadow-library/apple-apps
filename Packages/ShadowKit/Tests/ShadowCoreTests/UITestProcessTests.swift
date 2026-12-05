import Foundation
import ShadowCore
import Testing

@Suite("UITestProcess", TestTimeLimit.quick)
struct UITestProcessTests {
  private static let owner = "com.shadow.apps.memoir"
  private static let developer = "dev.shadow.apps.memoir"
  private static let variant = "test.shadow.apps.memoir"
  private static let uiTestLaunches = [["-ShadowUITest"], ["-ShadowUITest", "-ShadowUITestVault", "bogus"], ["-ShadowUITestScenario", "fresh"]]

  @Test("should tell the .uitest variant from every other bundle id")
  func shouldRecogniseTheVariant() {
    #expect(UITestBundle.isUITest(Self.variant))
    for other in [nil, Self.owner, Self.developer, "test.shadow.apps.", "com.shadow.apps.memoir.uitest", "test.shadow.apps.memoir.uitests.xctrunner", "TEST.shadow.apps.memoir"] {
      #expect(!UITestBundle.isUITest(other), "\(other ?? "nil")")
    }
  }

  @Test("should derive the variant's id from the app's, leaving a variant's own id alone")
  func shouldDeriveTheVariantID() {
    #expect(UITestBundle.identifier(for: Self.owner) == Self.variant)
    #expect(UITestBundle.identifier(for: Self.developer) == Self.variant)
    #expect(UITestBundle.identifier(for: Self.variant) == Self.variant)
    #expect(UITestBundle.identifier(for: "org.example.app") == "test.shadow.apps.org.example.app")
  }

  @Test("should admit UI-test mode only in the .uitest bundle, whether or not the options parse", arguments: uiTestLaunches)
  func shouldAdmitUITestModeOnlyInTheVariant(arguments: [String]) throws {
    try UITestProcess(arguments: arguments, bundleIdentifier: Self.variant).validate()
    #expect(throws: UITestLaunchError.notUITestBundle(Self.owner)) { try UITestProcess(arguments: arguments, bundleIdentifier: Self.owner).validate() }
    #expect(throws: UITestLaunchError.notUITestBundle(nil)) { try UITestProcess(arguments: arguments).validate() }
    #expect(throws: UITestLaunchError.notUITestBundle(Self.owner)) {
      try UITestProcess(arguments: arguments, bundleIdentifier: Self.owner, isHostedByTests: true).validate()
    }
  }

  @Test("should refuse the .uitest bundle started outside UI-test mode, unless it hosts tests")
  func shouldRefuseTheVariantOutsideUITestMode() throws {
    #expect(throws: UITestLaunchError.uiTestBundleOutsideUITest(Self.variant)) {
      try UITestProcess(arguments: ["/path/to/Memoir", "-ShadowDemo"], bundleIdentifier: Self.variant).validate()
    }
    try UITestProcess(arguments: ["/path/to/Memoir"], bundleIdentifier: Self.variant, isHostedByTests: true).validate()
  }

  @Test("should treat a Debug build's dev id like the owner's: no UI-test mode and no hosted tests", arguments: uiTestLaunches)
  func shouldRefuseTheDeveloperBuild(arguments: [String]) throws {
    #expect(throws: UITestLaunchError.notUITestBundle(Self.developer)) { try UITestProcess(arguments: arguments, bundleIdentifier: Self.developer).validate() }
    #expect(throws: UITestLaunchError.ownerAppHostingTests(Self.developer)) {
      try UITestProcess(arguments: ["/path/to/Memoir"], bundleIdentifier: Self.developer, isHostedByTests: true).validate()
    }
    try UITestProcess(arguments: ["/path/to/Memoir"], bundleIdentifier: Self.developer).validate()
  }

  @Test("should refuse the owner's app hosting tests, and leave the owner's launches and other test processes alone")
  func shouldRefuseTheOwnerHostingTests() throws {
    #expect(throws: UITestLaunchError.ownerAppHostingTests(Self.owner)) {
      try UITestProcess(arguments: ["/path/to/Memoir"], bundleIdentifier: Self.owner, isHostedByTests: true).validate()
    }
    try UITestProcess(arguments: ["/path/to/Memoir", "-ShadowDemo"], bundleIdentifier: Self.owner).validate()
    for tool in [nil, "com.apple.dt.xctest.tool", "com.shadow.apps.", "com.shadow.apps.memoir.uitests.xctrunner", "com.shadow.apps.memoir.tests"] {
      try UITestProcess(arguments: ["xctest"], bundleIdentifier: tool, isHostedByTests: true).validate()
    }
  }

  @Test("should keep the keychain from a UI-test launch and the .uitest bundle, but not from its test host or the owner's app")
  func shouldDecideKeychainIsolation() {
    #expect(UITestProcess(arguments: ["-ShadowUITestBogus"], bundleIdentifier: Self.owner).isolatesOwnerData)
    #expect(UITestProcess(arguments: [], bundleIdentifier: Self.variant).isolatesOwnerData)
    #expect(!UITestProcess(arguments: [], bundleIdentifier: Self.variant, isHostedByTests: true).isolatesOwnerData)
    #expect(!UITestProcess(arguments: ["-ShadowDemo"], bundleIdentifier: Self.owner).isolatesOwnerData)
  }

  @Test("should keep every process of the .uitest bundle, its test host included, and every UI-test launch to uitest- zones")
  func shouldDecideZoneIsolation() {
    #expect(UITestProcess(arguments: ["-ShadowUITestBogus"], bundleIdentifier: Self.owner).reachesOnlyUITestZones)
    #expect(UITestProcess(arguments: [], bundleIdentifier: Self.variant).reachesOnlyUITestZones)
    #expect(UITestProcess(arguments: [], bundleIdentifier: Self.variant, isHostedByTests: true).reachesOnlyUITestZones)
    #expect(!UITestProcess(arguments: ["-ShadowDemo"], bundleIdentifier: Self.owner).reachesOnlyUITestZones)
    #expect(!UITestProcess(arguments: [], bundleIdentifier: Self.owner, isHostedByTests: true).reachesOnlyUITestZones)
  }

  @Test("should ask for a device token only in the owner's app launched as itself")
  func shouldDecidePushRegistration() {
    #expect(UITestProcess(arguments: ["/path/to/Memoir"], bundleIdentifier: Self.owner).registersForRemoteNotifications)
    #expect(!UITestProcess(arguments: ["-ShadowUITest"], bundleIdentifier: Self.variant).registersForRemoteNotifications)
    #expect(!UITestProcess(arguments: ["-ShadowUITestBogus"], bundleIdentifier: Self.owner).registersForRemoteNotifications)
    #expect(!UITestProcess(arguments: [], bundleIdentifier: Self.variant, isHostedByTests: true).registersForRemoteNotifications)
    #expect(!UITestProcess(arguments: [], bundleIdentifier: Self.variant).registersForRemoteNotifications)
    #expect(!UITestProcess(arguments: [], bundleIdentifier: Self.owner, isHostedByTests: true).registersForRemoteNotifications)
  }

  @Test("should take this test process as an ordinary one: no UI-test arguments, no .uitest bundle")
  func shouldReadThisProcess() throws {
    let current = UITestProcess.current
    #expect(!current.requestsUITest)
    #expect(!current.isUITestBundle)
    try current.validate()
  }

  @Test("should code the bundle refusals")
  func shouldCodeTheRefusals() {
    #expect(UITestLaunchError.notUITestBundle(nil).code == "uitest-launch.not-uitest-bundle")
    #expect(UITestLaunchError.uiTestBundleOutsideUITest(Self.variant).code == "uitest-launch.uitest-bundle-outside-uitest")
    #expect(UITestLaunchError.ownerAppHostingTests(Self.owner).code == "uitest-launch.owner-app-hosting-tests")
    #expect(UITestLaunchError.notUITestBundle(Self.owner).errorDescription?.contains(Self.owner) == true)
  }
}
