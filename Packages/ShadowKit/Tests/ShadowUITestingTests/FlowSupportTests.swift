import CoreGraphics
import Foundation
import ShadowCore
import ShadowDesignSystem
import Testing
import XCTest

@testable import ShadowUITesting

@Suite("FlowNaming", TestTimeLimit.quick)
struct FlowNamingTests {
  @Test(
    "should slug a step title",
    arguments: [
      ("Choose Money", "choose-money"),
      ("  Home's limit: 4 000 kr. ", "home-s-limit-4-000-kr"),
      ("Café crème", "cafe-creme"),
      ("ＦＵＬＬ width", "full-width"),
      ("日本語", "step"),
      ("!!!", "step"),
      (String(repeating: "ab ", count: 40), String(String(repeating: "ab-", count: 20).dropLast())),
    ])
  func shouldSlugStepTitle(title: String, slug: String) {
    #expect(FlowNaming.slug(title) == slug)
    #expect(FlowNaming.slug(title).count <= FlowNaming.maximumSlugLength)
  }

  @Test("should name a screenshot by flow, two-digit index and slug")
  func shouldNameScreenshot() {
    #expect(FlowNaming.screenshotName(flowID: "accrue.onboarding.money-only", index: 1, title: "Choose Money") == "accrue.onboarding.money-only/01-choose-money.png")
    #expect(FlowNaming.screenshotName(flowID: "a", index: 12, title: "x") == "a/12-x.png")
    #expect(FlowNaming.screenshotName(flowID: "a", index: 100, title: "x") == "a/100-x.png")
    #expect(FlowNaming.activityName(index: 3, title: "Open Money") == "03 Open Money")
  }

  @Test(
    "should turn XCTest's test name into class and method",
    arguments: [
      ("-[OnboardingFlows testShouldOnboardForMoneyOnly]", "OnboardingFlows/testShouldOnboardForMoneyOnly()"),
      ("-[AccrueUITests.OnboardingFlows testShouldOnboard]", "OnboardingFlows/testShouldOnboard()"),
      ("-[S1SpikeTests testSpikePass]", "S1SpikeTests/testSpikePass()"),
      ("-[S1SpikeTests testSpikePass()]", "S1SpikeTests/testSpikePass()"),
      ("OnboardingFlows.testShouldOnboard", "OnboardingFlows.testShouldOnboard"),
    ])
  func shouldTurnTestNameIntoIdentifier(name: String, identifier: String) {
    #expect(FlowNaming.testIdentifier(fromTestName: name) == identifier)
  }

  @Test("should accept dot-separated lowercase flow ids only")
  func shouldValidateFlowIDs() {
    #expect(FlowNaming.isValidFlowID("accrue.onboarding.money-only"))
    #expect(FlowNaming.isValidFlowID("accrue"))
    for invalid in ["", "accrue.", ".accrue", "accrue..x", "Accrue.x", "accrue/x", "accrue.-x", "accrue x"] { #expect(!FlowNaming.isValidFlowID(invalid), "\(invalid)") }
  }
}

@Suite("ScreenshotSettler", TestTimeLimit.quick)
struct ScreenshotSettlerTests {
  private static func settle(_ frames: [Data?], polls: Int = 10) -> (shot: Data?, captures: Int, sleeps: [TimeInterval]) {
    var remaining = frames
    var captures = 0
    var sleeps: [TimeInterval] = []
    let shot = ScreenshotSettler(interval: 0.3, maximumPolls: polls).settle(
      capture: {
        captures += 1
        return remaining.isEmpty ? nil : remaining.removeFirst()
      }, sleep: { sleeps.append($0) })
    return (shot, captures, sleeps)
  }

  @Test("should return once two consecutive captures match")
  func shouldReturnOnceTwoCapturesMatch() {
    let result = Self.settle([Data([1]), Data([2]), Data([2]), Data([3])])
    #expect(result.shot == Data([2]))
    #expect(result.captures == 3)
    #expect(result.sleeps == [0.3, 0.3])
  }

  @Test("should give up after its polls and return the last capture")
  func shouldGiveUpAfterItsPolls() {
    let result = Self.settle((0..<10).map { Data([UInt8($0)]) }, polls: 3)
    #expect(result.shot == Data([3]))
    #expect(result.captures == 4)
  }

  @Test("should never settle on blank frames, so a slow page is taken once it has drawn")
  func shouldWaitPastBlankFrames() {
    var remaining = [Data([0]), Data([0]), Data([0]), Data([7]), Data([7])]
    var captures = 0
    let shot = ScreenshotSettler(interval: 0.3, maximumPolls: 10).settle(
      capture: {
        captures += 1
        return remaining.removeFirst()
      }, sleep: { _ in }, isBlank: { $0 == Data([0]) })
    #expect(shot == Data([7]))
    #expect(captures == 5)
  }

  @Test("should keep the last blank frame when the page never draws")
  func shouldKeepLastBlankFrame() {
    let shot = ScreenshotSettler(interval: 0.3, maximumPolls: 3).settle(capture: { Data([0]) }, sleep: { _ in }, isBlank: { _ in true })
    #expect(shot == Data([0]))
  }

  @Test("should return nothing when there is nothing to capture, and the last frame when capturing stops")
  func shouldHandleMissingCaptures() {
    #expect(Self.settle([nil]).shot == nil)
    #expect(Self.settle([Data([1]), nil]).shot == Data([1]))
  }
}

@Suite("UITestEnvironment", TestTimeLimit.quick)
struct UITestEnvironmentTests {
  @Test("should run only when the runner set the flag to 1")
  func shouldRunOnlyWhenFlagIsOne() throws {
    try UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1"]).requireRun()
    for variables in [[:], ["SHADOW_UITEST_RUN": "0"], ["SHADOW_UITEST_RUN": "true"], ["TEST_RUNNER_SHADOW_UITEST_RUN": "1"]] {
      #expect(throws: XCTSkip.self) { try UITestEnvironment(variables: variables).requireRun() }
    }
  }

  @Test("should read the run id and the rendezvous directory")
  func shouldReadRunIDAndRendezvous() {
    let environment = UITestEnvironment(variables: ["SHADOW_UITEST_RUN_ID": "20261126-101500-f042187", "SHADOW_UITEST_RENDEZVOUS": "/tmp/run/rendezvous"])
    #expect(environment.runID == "20261126-101500-f042187")
    #expect(environment.rendezvousDirectory?.path(percentEncoded: false) == "/tmp/run/rendezvous/")
    let empty = UITestEnvironment(variables: ["SHADOW_UITEST_RUN_ID": "", "SHADOW_UITEST_RENDEZVOUS": ""])
    #expect(empty.runID == nil && empty.rendezvousDirectory == nil)
  }

  @Test("should select every flow when the runner named none", arguments: [[:], ["SHADOW_UITEST_FLOWS": ""], ["SHADOW_UITEST_FLOWS": " , ,"]])
  func shouldSelectEveryFlowWithoutList(variables: [String: String]) throws {
    let environment = UITestEnvironment(variables: variables)
    #expect(environment.selectedFlows.isEmpty)
    #expect(environment.selects(flowID: "accrue.smoke.launch", tags: []))
    try environment.requireSelected(flowID: "accrue.smoke.launch", tags: ["smoke"])
  }

  @Test("should select a flow by its exact id or any of its tags")
  func shouldSelectFlowByIDOrTag() throws {
    let environment = UITestEnvironment(variables: ["SHADOW_UITEST_FLOWS": " accrue.onboarding.money-only , money,"])
    #expect(environment.selectedFlows == ["accrue.onboarding.money-only", "money"])
    #expect(environment.selects(flowID: "accrue.onboarding.money-only", tags: []))
    #expect(environment.selects(flowID: "accrue.budgets.create", tags: ["budgets", "money"]))
    #expect(!environment.selects(flowID: "accrue.onboarding", tags: ["onboarding"]))
    #expect(!environment.selects(flowID: "accrue.onboarding.money-only.extra", tags: ["Money"]))
    try environment.requireSelected(flowID: "accrue.budgets.create", tags: ["money"])
  }

  @Test("should skip a flow the runner did not select, naming the selection, the id and the tags")
  func shouldSkipUnselectedFlow() {
    let environment = UITestEnvironment(variables: ["SHADOW_UITEST_FLOWS": "money"])
    do {
      try environment.requireSelected(flowID: "accrue.smoke.launch", tags: ["smoke", "launch"])
      Issue.record("an unselected flow ran")
    } catch let skip as XCTSkip {
      let message = skip.message ?? ""
      #expect(message.contains("money") && message.contains("SHADOW_UITEST_FLOWS") && message.contains("accrue.smoke.launch") && message.contains("smoke, launch"))
    } catch {
      Issue.record("expected a skip, not \(error)")
    }
    #expect(throws: XCTSkip.self) { try environment.requireSelected(flowID: "accrue.smoke.launch", tags: []) }
  }

  @Test("should give a flow without an appearance the run's, and keep one the flow names")
  func shouldApplyTheRunsAppearance() {
    let dark = UITestEnvironment(variables: ["SHADOW_UITEST_APPEARANCE": "dark"])
    #expect(dark.appearance == .dark)
    #expect(dark.launch(for: UITestLaunch(scenario: "fresh")).appearance == .dark)
    #expect(dark.launch(for: UITestLaunch(scenario: "fresh", appearance: .light)).appearance == .light)
    #expect(UITestEnvironment(variables: [:]).launch(for: UITestLaunch(scenario: "fresh")).appearance == nil)
    #expect(UITestEnvironment(variables: ["SHADOW_UITEST_APPEARANCE": "Dark"]).appearance == nil)
  }

  @Test("should skip a default-size test only in a run at another text size")
  func shouldSkipDefaultSizeTestsAtOtherSizes() throws {
    try UITestEnvironment(variables: [:]).requireDefaultContentSize()
    try UITestEnvironment(variables: ["SHADOW_UITEST_CONTENT_SIZE": "large"]).requireDefaultContentSize()
    #expect(throws: XCTSkip.self) {
      try UITestEnvironment(variables: ["SHADOW_UITEST_CONTENT_SIZE": "accessibility-extra-extra-extra-large"]).requireDefaultContentSize()
    }
  }

  @Test("should refuse a malformed run id")
  func shouldRefuseMalformedRunID() {
    #expect(throws: FlowError.invalidRunID("Run 1")) { try UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1", "SHADOW_UITEST_RUN_ID": "Run 1"]).requireRun() }
  }
}

@Suite("UITestLaunch", TestTimeLimit.quick)
struct UITestLaunchTests {
  private static let runID = "20261126-101500-f042187"

  @Test("should add the pinned locale after the contract's arguments")
  func shouldAddPinnedLocale() throws {
    let launch = UITestLaunch(scenario: "fresh", appearance: .light)
    let options = try launch.options(runID: nil)
    #expect(try launch.arguments(runID: nil) == options.arguments + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + UITestLaunch.platformArguments)
    #expect(try UITestLaunchOptions(arguments: launch.arguments(runID: nil)) == options)
    #expect(options.scenario == "fresh" && options.appearance == .light && options.runID == nil)
  }

  @Test("should ignore saved window state on the Mac only, and keep every launch argument paired with a value")
  func shouldIgnoreSavedStateOnTheMacOnly() throws {
    #if os(macOS)
      #expect(UITestLaunch.platformArguments == ["-ApplePersistenceIgnoreState", "YES"])
    #else
      #expect(UITestLaunch.platformArguments.isEmpty)
    #endif
    let arguments = try UITestLaunch(scenario: "fresh").arguments(runID: nil)
    #expect(arguments.count.isMultiple(of: 2))
    for (index, argument) in arguments.enumerated() { #expect(argument.hasPrefix("-") == index.isMultiple(of: 2), "\(argument)") }
  }

  @Test("should shorten the window wait only after two launches in a row without a window, and restore it when one appears")
  func shouldShortenTheWaitOnlyAfterTwoMissedLaunches() {
    var watch = LaunchWindowWatch()
    #expect(watch.timeout == LaunchHealth.windowTimeout)
    watch.record(windowAppeared: false)
    #expect(watch.timeout == LaunchHealth.windowTimeout)
    watch.record(windowAppeared: false)
    #expect(watch.timeout == LaunchHealth.repeatedMissTimeout)
    watch.record(windowAppeared: true)
    #expect(watch.timeout == LaunchHealth.windowTimeout)
  }

  @Test("should take the run id from the runner and name the CloudKit zone after it")
  func shouldTakeRunIDFromRunner() throws {
    let live = try UITestLaunch(vault: .disk, sync: .cloudKit).options(runID: Self.runID)
    #expect(live.runID == Self.runID)
    #expect(live.vault == .disk)
    #expect(live.sync == .cloudKit(zone: "uitest-20261126-101500-f042187"))
    #expect(try UITestLaunch(sync: .cloudKitPaused).options(runID: Self.runID).sync == .cloudKitPaused(zone: "uitest-20261126-101500-f042187"))
    #expect(try UITestLaunch().options(runID: Self.runID).sync == .inert)
  }

  @Test("should name a disk vault by the key it is given and a memory vault by none")
  func shouldKeyOnlyADiskVault() throws {
    let disk = try UITestLaunch(vault: .disk).options(runID: Self.runID, vaultKey: "accrue.close.relaunch")
    #expect(disk.vaultKey == "accrue.close.relaunch")
    #expect(try UITestLaunch(vault: .disk).arguments(runID: Self.runID, vaultKey: "accrue.a").contains("-ShadowUITestVaultKey"))
    #expect(try UITestLaunch(vault: .disk).options(runID: Self.runID).vaultKey == nil)
    #expect(try UITestLaunch().options(runID: Self.runID, vaultKey: "accrue.a").vaultKey == nil)
    #expect(try !UITestLaunch().arguments(runID: Self.runID, vaultKey: "accrue.a").contains("-ShadowUITestVaultKey"))
  }

  @Test("should need a run id only for a disk vault or CloudKit")
  func shouldNeedRunIDOnlyForDiskOrCloudKit() {
    #expect(!UITestLaunch().needsRunID)
    #expect(UITestLaunch(vault: .disk).needsRunID)
    #expect(UITestLaunch(sync: .cloudKit).needsRunID)
    #expect(UITestLaunch(sync: .cloudKitPaused).needsRunID)
    #expect(throws: UITestLaunchError.cloudKitWithoutRunID) { try UITestLaunch(sync: .cloudKit).options(runID: nil) }
    #expect(throws: UITestLaunchError.diskVaultWithoutRunID) { try UITestLaunch(vault: .disk).options(runID: nil) }
  }

  @Test("should set TZ to the launch's zone and pin LANG, keeping the rest of Xcode's environment")
  func shouldPinTheZoneAndLocaleInTheEnvironment() throws {
    let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
    let base = ["DYLD_FRAMEWORK_PATH": "/x", "TZ": "America/New_York", "LANG": "de_DE.UTF-8"]

    #expect(UITestLaunch(timeZone: berlin).environment(merging: base) == ["DYLD_FRAMEWORK_PATH": "/x", "TZ": "Europe/Berlin", "LANG": "en_US.UTF-8"])
    #expect(UITestLaunch().environment(merging: base) == ["DYLD_FRAMEWORK_PATH": "/x", "LANG": "en_US.UTF-8"])
  }

  @Test("should target the .uitest variant of a named app, and the UI-test target's own application otherwise")
  func shouldTargetTheUITestVariant() {
    #expect(UITestLaunch(bundleIdentifier: "com.shadow.apps.accrue").targetBundleIdentifier == "test.shadow.apps.accrue")
    #expect(UITestLaunch(bundleIdentifier: "test.shadow.apps.accrue").targetBundleIdentifier == "test.shadow.apps.accrue")
    #expect(UITestLaunch().targetBundleIdentifier == nil)
  }

  @Test("should refuse choices the contract refuses when the flow runs")
  func shouldRefuseInvalidChoicesAtRunTime() {
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestScenario", value: "Fresh")) { try UITestLaunch(scenario: "Fresh").options(runID: nil) }
  }
}

@Suite("UITestDevice", TestTimeLimit.quick)
struct UITestDeviceTests {
  @Test("should name the system with its version, leaving out a zero patch")
  func shouldNameSystem() {
    #expect(UITestDevice.osName("iOS", OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)) == "iOS 27.2")
    #expect(UITestDevice.osName("macOS", OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)) == "macOS 27.2.1")
  }

  @Test("should choose the value for its kind")
  func shouldChooseValueForKind() {
    #expect(UITestDevice(kind: .phone, model: "", os: "").choose(phone: "tab", mac: "sidebar") == "tab")
    #expect(UITestDevice(kind: .mac, model: "", os: "").choose(phone: "tab", mac: "sidebar") == "sidebar")
    #expect(UITestDevice(kind: .pad, model: "", os: "").choose(phone: "tab", mac: "sidebar") == "tab")
    #expect(UITestDevice(kind: .pad, model: "", os: "").choose(phone: "tab", pad: "split", mac: "sidebar") == "split")
  }

  @MainActor
  @Test("should describe the Mac it runs on")
  func shouldDescribeThisMac() {
    let device = UITestDevice.current
    #expect(device.kind == .mac)
    #expect(device.os.hasPrefix("macOS "))
    #expect(!device.model.isEmpty)
  }
}

@Suite("AuditKind", TestTimeLimit.quick)
struct AuditKindTests {
  @Test("should name each audit type by its bit")
  func shouldNameEachAuditType() {
    let names = [0, 1, 2, 3, 16, 17, 18, 32, 33].map { AuditKind.name(rawValue: 1 << UInt64($0)) }
    #expect(
      names == ["contrast", "element-detection", "hit-region", "sufficient-element-description", "dynamic-type", "text-clipped", "trait", "action", "parent-child"])
    #expect(AuditKind.name(rawValue: 1 << 40) == "other")
  }
}

@Suite("Flow", TestTimeLimit.quick)
struct FlowTests {
  private static let running = UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1", "SHADOW_UITEST_RUN_ID": "r1"])

  private static func flow(
    id: String = "accrue.sample", launch: UITestLaunch = UITestLaunch(scenario: "fresh"), steps: [Step]? = nil, devices: Set<UITestDevice.Kind> = [.phone, .mac]
  ) -> Flow {
    Flow(id: id, title: "Sample", app: "Accrue", launch: launch, devices: devices, steps: steps ?? [Step("One", expected: "1") { _ in }])
  }

  @Test("should take its scenario from the launch")
  func shouldTakeScenarioFromLaunch() {
    #expect(Self.flow().scenario == "fresh")
  }

  @Test("should refuse a flow it could not record")
  func shouldRefuseInvalidFlows() throws {
    try Self.flow().validate()
    #expect(throws: FlowError.self) { try Self.flow(id: "Accrue/Sample").validate() }
    #expect(throws: FlowError.self) { try Self.flow(steps: []).validate() }
    #expect(throws: FlowError.self) { try Self.flow(steps: [Step("One", expected: "") { _ in }]).validate() }
    #expect(throws: FlowError.self) { try Self.flow(devices: []).validate() }
    try Flow(id: "accrue.pad", title: "Pad", app: "Accrue", devices: [.pad], orientation: .landscape, steps: [Step("One", expected: "1") { _ in }]).validate()
    #expect(throws: FlowError.self) {
      try Flow(id: "accrue.pad", title: "Pad", app: "Accrue", devices: [.pad, .mac], orientation: .landscape, steps: [Step("One", expected: "1") { _ in }]).validate()
    }
  }

  @Test("should run on the iPhone and the Mac unless the flow names the iPad")
  func shouldLeaveTheiPadOutByDefault() {
    let flow = Flow(id: "accrue.sample", title: "Sample", app: "Accrue", steps: [Step("One", expected: "1") { _ in }])
    #expect(flow.devices == [.phone, .mac])
    #expect(flow.orientation == nil)
  }

  @Test("should skip a disk-vault or CloudKit flow outside the runner instead of failing", arguments: [UITestLaunch(vault: .disk), UITestLaunch(sync: .cloudKit)])
  func shouldSkipRunIDFlowOutsideRunner(launch: UITestLaunch) throws {
    #expect(throws: XCTSkip.self) { try Self.flow(launch: launch).prepare(environment: UITestEnvironment(variables: [:])) }
    #expect(throws: XCTSkip.self) { try Self.flow(launch: launch).prepare(environment: UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1"])) }
    #expect(try Self.flow(launch: launch).prepare(environment: Self.running).runID == "r1")
  }

  @Test("should skip a flow the runner did not select before validating it, and prepare one selected by id or by tag")
  func shouldSkipUnselectedFlowBeforeValidatingIt() throws {
    let selecting = UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1", "SHADOW_UITEST_FLOWS": "smoke"])
    #expect(throws: FlowError.self) { try Self.flow(id: "Bad").prepare(environment: Self.running) }
    #expect(throws: XCTSkip.self) { try Self.flow(id: "Bad").prepare(environment: selecting) }
    let byID = UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1", "SHADOW_UITEST_FLOWS": "accrue.smoke"])
    #expect(try Self.flow(id: "accrue.smoke").prepare(environment: byID).scenario == "fresh")
    #expect(try Flow(id: "accrue.other", title: "Other", app: "Accrue", tags: ["smoke"], steps: [Step("One", expected: "1") { _ in }]).prepare(environment: selecting).runID == nil)
  }

  @Test("should key a disk-vault flow's vault by its id, so each flow of a run opens its own")
  func shouldKeyDiskVaultByFlow() throws {
    let first = try Self.flow(id: "accrue.close.a", launch: UITestLaunch(vault: .disk)).prepare(environment: Self.running)
    let second = try Self.flow(id: "accrue.close.b", launch: UITestLaunch(vault: .disk)).prepare(environment: Self.running)
    #expect(first.vaultKey == "accrue.close.a")
    #expect(second.vaultKey == "accrue.close.b")
    #expect(first.runID == second.runID)
    #expect(try Self.flow(id: "accrue.close.a").prepare(environment: Self.running).vaultKey == nil)
    let long = "accrue." + String(repeating: "a", count: 90)
    #expect(throws: UITestLaunchError.invalidValue(flag: "-ShadowUITestVaultKey", value: long)) {
      try Self.flow(id: long, launch: UITestLaunch(vault: .disk)).prepare(environment: Self.running)
    }
  }

  @Test("should run an in-memory flow without a run id")
  func shouldRunInMemoryFlowWithoutRunID() throws {
    let options = try Self.flow().prepare(environment: UITestEnvironment(variables: ["SHADOW_UITEST_RUN": "1"]))
    #expect(options.runID == nil && options.scenario == "fresh")
  }

  @Test("should fail rather than skip a flow the runner ran with invalid choices")
  func shouldFailFlowWithInvalidChoices() {
    #expect(throws: UITestLaunchError.self) { try Self.flow(launch: UITestLaunch(scenario: "Fresh")).prepare(environment: Self.running) }
    #expect(throws: FlowError.self) { try Self.flow(id: "Bad").prepare(environment: Self.running) }
  }

  @Test("should default a step to the flow's audit and the app's screenshot")
  func shouldDefaultStepAuditAndScreenshot() {
    let step = Step("One", expected: "1") { _ in }
    #expect(step.audit == .inherit)
    #expect(step.screenshot == .app)
  }

  @Test("should record where each step is declared")
  func shouldRecordWhereStepIsDeclared() {
    let line = #line + 1
    let step = Step("One", expected: "1") { _ in }
    #expect(step.line == line)
    #expect(step.file.hasSuffix("FlowSupportTests.swift"))
  }
}

@MainActor
@Suite("FlowContext", TestTimeLimit.quick)
struct FlowContextTests {
  @Test("should confirm sheets with the design system's confirm identifier")
  func shouldUseDesignSystemSheetConfirmIdentifier() {
    #expect(FlowContext.sheetConfirmIdentifier == ShadowSheetConfirm.accessibilityIdentifier)
    #expect(FlowContext.bottomAccessoryIdentifier == ShadowBottomAccessory.accessibilityIdentifier)
  }
}

@MainActor
@Suite("XCUIElementTree", TestTimeLimit.quick)
struct XCUIElementTreeTests {
  @Test(
    "should map each XCUI element type to its role",
    arguments: [
      (XCUIElement.ElementType.button, UIElementRole.button), (.textField, .textField), (.secureTextField, .secureTextField), (.textView, .textView),
      (.searchField, .searchField), (.switch, .switch), (.toggle, .toggle), (.checkBox, .checkBox), (.picker, .picker), (.popUpButton, .popUpButton),
      (.stepper, .stepper), (.datePicker, .datePicker), (.menuButton, .menuButton), (.link, .link), (.tab, .tab), (.segmentedControl, .segmentedControl),
      (.slider, .slider), (.radioGroup, .radioGroup), (.radioButton, .radioButton), (.comboBox, .comboBox), (.keyboard, .keyboard), (.window, .window),
      (.application, .application), (.alert, .alert), (.scrollBar, .scrollBar), (.staticText, .other), (.image, .other),
    ])
  func shouldMapElementTypes(type: XCUIElement.ElementType, role: UIElementRole) {
    #expect(XCUIElementTree.role(of: type) == role)
  }

  @Test("should map a type to every interactive role")
  func shouldReachEveryInteractiveRole() {
    let types: [XCUIElement.ElementType] = [
      .button, .textField, .secureTextField, .textView, .searchField, .switch, .toggle, .checkBox, .picker, .popUpButton, .stepper, .datePicker, .menuButton, .link, .tab,
      .segmentedControl, .slider, .radioGroup, .radioButton, .comboBox,
    ]
    #expect(Set(types.map(XCUIElementTree.role(of:))) == UIElementRole.interactive)
  }
}

@Suite("RevealPolicy", TestTimeLimit.quick)
struct RevealPolicyTests {
  private static let area = CGRect(x: 0, y: 100, width: 400, height: 600)

  private static func frame(midY: Double) -> CGRect { CGRect(x: 0, y: midY - 20, width: 100, height: 40) }

  @Test(
    "should accept an element only when its centre is inside the uncovered area",
    arguments: [(101.0, true), (400.0, true), (699.0, true), (99.0, false), (701.0, false), (900.0, false)])
  func shouldRequireCentreInsideArea(midY: Double, isClear: Bool) {
    #expect(RevealPolicy.isClear(Self.frame(midY: midY), in: Self.area) == isClear)
  }

  @Test("should not accept an empty frame")
  func shouldRejectEmptyFrame() {
    #expect(!RevealPolicy.isClear(.zero, in: Self.area))
  }

  @Test("should scroll towards the end for an element below the middle and back for one above it")
  func shouldChooseDirectionFromFrame() {
    #expect(RevealPolicy.direction(of: Self.frame(midY: 900), in: Self.area, searchingTowardsEnd: false) == .towardsEnd)
    #expect(RevealPolicy.direction(of: Self.frame(midY: 50), in: Self.area, searchingTowardsEnd: true) == .towardsStart)
  }

  @Test("should search in the requested direction while the element is missing", arguments: [true, false])
  func shouldSearchWhileMissing(towardsEnd: Bool) {
    #expect(RevealPolicy.direction(of: nil, in: Self.area, searchingTowardsEnd: towardsEnd) == (towardsEnd ? .towardsEnd : .towardsStart))
  }
}

@Suite("FlowError", TestTimeLimit.quick)
struct FlowErrorTests {
  @Test("should name the direction and whether the element ever appeared")
  func shouldDescribeNotRevealed() {
    let missing = FlowError.elementNotRevealed(identifier: "accrue.a", direction: .towardsEnd, existed: false)
    #expect(missing.errorDescription == "“accrue.a” could not be scrolled into view (last scrolled towards the end): it never appeared in the scrolled content.")
    #expect(FlowError.elementNotRevealed(identifier: "accrue.a", direction: nil, existed: true).errorDescription?.hasSuffix("it exists but is covered or not hittable.") == true)
    #expect(FlowError.elementDisabled(identifier: "accrue.a", timeout: 30).code == "uitest-flow.element-disabled")
  }
}
