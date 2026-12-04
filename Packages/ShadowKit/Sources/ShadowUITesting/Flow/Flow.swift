import Foundation
import ShadowCore
import XCTest

public enum UITestOrientation: String, Sendable, CaseIterable {
  case portrait
  case landscape
}

public struct Flow {
  /// The devices a flow runs on unless it names its own: the iPad joins only the flows written for its layouts.
  public static let defaultDevices: Set<UITestDevice.Kind> = [.phone, .mac]

  public let id: String
  public let title: String
  public let app: String
  public let checklist: [String]
  public let tags: [String]
  public let launch: UITestLaunch
  /// The devices the flow is written for; on any other it is skipped, with a manifest saying so.
  public let devices: Set<UITestDevice.Kind>
  /// Set before the launch and turned back to portrait afterwards; nil leaves the device as it is held.
  public let orientation: UITestOrientation?
  public let audit: AuditPolicy
  public let coverageExemptions: [CoverageExemption]
  public let steps: [Step]

  public init(
    id: String, title: String, app: String, checklist: [String] = [], tags: [String] = [], launch: UITestLaunch = UITestLaunch(),
    devices: Set<UITestDevice.Kind> = defaultDevices, orientation: UITestOrientation? = nil, audit: AuditPolicy = .report, coverageExemptions: [CoverageExemption] = [],
    steps: [Step]
  ) {
    self.id = id
    self.title = title
    self.app = app
    self.checklist = checklist
    self.tags = tags
    self.launch = launch
    self.devices = devices
    self.orientation = orientation
    self.audit = audit
    self.coverageExemptions = coverageExemptions
    self.steps = steps
  }

  public var scenario: String? { launch.scenario }

  /// Skips unless the runner set `SHADOW_UITEST_RUN=1` (and a run id, for a disk vault or CloudKit); the manifest is attached in teardown whatever happens to the test.
  /// It turns `continueAfterFailure` on, which Xcode's template turns off, since a test stopped at its first failure never takes that step's screenshot.
  @MainActor
  public func run(in testCase: XCTestCase, environment: UITestEnvironment = .current) throws {
    try prepare(environment: environment)
    testCase.continueAfterFailure = true
    let device = UITestDevice.current
    let launch = environment.launch(for: self.launch)
    let recorder = FlowRecorder(header: header(device: device, testCase: testCase, environment: environment), steps: steps.map(\.plan), startedAt: Date())
    let app = try launch.application(runID: environment.runID, vaultKey: id)
    let driver = XCUIFlowDriver(app: app, device: device, testCase: testCase, recorder: recorder)
    let observer = FlowIssueObserver(recorder: recorder, testCase: testCase)
    XCTestObservationCenter.shared.addTestObserver(observer)
    testCase.addTeardownBlock { @MainActor in
      XCTestObservationCenter.shared.removeTestObserver(observer)
      guard let data = try? recorder.manifest(endedAt: Date()).jsonData() else { return }
      driver.attachManifest(data)
    }
    guard devices.contains(device.kind) else {
      let reason = "The flow is written for \(devices.map(\.rawValue).sorted().joined(separator: " and ")), not \(device.kind.rawValue)"
      recorder.skipAll(reason)
      throw XCTSkip(reason)
    }
    if let orientation {
      DeviceOrientation.hold(orientation)
      testCase.addTeardownBlock { @MainActor in DeviceOrientation.hold(.portrait) }
    }
    let context = FlowContext(app: app, device: device, environment: environment, launch: launch, vaultKey: id, recorder: recorder)
    let sequencer = FlowSequencer(
      flowID: id, steps: steps.map { $0.sequenced(in: context) }, recorder: recorder, driver: driver, auditPolicy: audit, exemptions: coverageExemptions, now: Date.init)
    if let skip = sequencer.run() { throw skip }
  }

  /// Everything that can stop a flow before XCUI is touched: the runner gate, the runner's flow selection, the run id a disk vault or CloudKit needs, the flow's shape and
  /// its launch options. A disk vault is keyed by the flow's id, so each flow of a run opens its own.
  @discardableResult
  func prepare(environment: UITestEnvironment) throws -> UITestLaunchOptions {
    try environment.requireRun()
    try environment.requireSelected(flowID: id, tags: tags)
    if launch.needsRunID, environment.runID == nil {
      throw XCTSkip("A disk vault or CloudKit needs the runner's run id (\(UITestEnvironment.runIDVariable)); this flow runs only from Scripts/ui-test-run.sh")
    }
    try validate()
    return try environment.launch(for: launch).options(runID: environment.runID, vaultKey: id)
  }

  func validate() throws(FlowError) {
    guard FlowNaming.isValidFlowID(id) else { throw .invalidFlow("the id “\(id)” is not dot-separated segments of a-z, 0-9 and -") }
    guard !title.isEmpty, !app.isEmpty else { throw .invalidFlow("it needs a title and an app") }
    guard !steps.isEmpty else { throw .invalidFlow("it has no steps") }
    guard !devices.isEmpty else { throw .invalidFlow("it names no device") }
    guard orientation == nil || !devices.contains(.mac) else { throw .invalidFlow("a Mac has no orientation, so a flow that sets one names only the iPhone and iPad") }
    guard steps.allSatisfy({ !$0.title.isEmpty && !$0.expected.isEmpty }) else { throw .invalidFlow("every step needs a title and an expected sentence") }
  }

  func header(device: UITestDevice, testCase: XCTestCase, environment: UITestEnvironment) -> FlowHeader {
    FlowHeader(
      app: app, flowID: id, title: title, checklist: checklist, tags: tags, scenario: scenario, device: device,
      testIdentifier: FlowNaming.testIdentifier(fromTestName: testCase.name), runID: environment.runID)
  }
}

enum DeviceOrientation {
  @MainActor
  static func hold(_ orientation: UITestOrientation) {
    #if os(iOS)
      XCUIDevice.shared.orientation = orientation == .portrait ? .portrait : .landscapeLeft
    #endif
  }
}

extension Step {
  var plan: StepPlan { StepPlan(title: title, expected: expected) }

  @MainActor
  func sequenced(in context: FlowContext) -> SequencedStep {
    SequencedStep(plan: plan, audit: audit, screenshot: screenshot, exemptions: coverageExemptions, file: file, line: line) {
      try action(context)
      try assertions(context)
    }
  }
}
