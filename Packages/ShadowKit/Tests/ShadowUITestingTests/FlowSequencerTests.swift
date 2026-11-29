import CoreGraphics
import Foundation
import Testing
import XCTest

@testable import ShadowUITesting

@MainActor
private final class FakeDriver: FlowDriver {
  let recorder: FlowRecorder
  var launchFailure: StepFailure?
  var launchRetries = false
  var audit: Result<[FlowManifest.AuditIssue], any Error> = .success([])
  var tree = UIElementNode(role: .application, frame: CGRect(x: 0, y: 0, width: 400, height: 800))
  var screenshot: Data? = Data([1, 2, 3])
  private(set) var events: [String] = []
  private(set) var reported: [StepFailure] = []
  private(set) var attached: [String] = []
  private(set) var targets: [StepScreenshot] = []

  init(recorder: FlowRecorder) { self.recorder = recorder }

  func launch() -> Bool {
    events.append("launch")
    if let launchFailure { recorder.record(launchFailure) }
    return launchRetries
  }

  func runActivity(named name: String, _ body: () -> Void) {
    events.append("activity \(name)")
    body()
  }

  func settledScreenshot(of target: StepScreenshot) -> Data? {
    events.append("screenshot")
    targets.append(target)
    return screenshot
  }

  func attachScreenshot(_ png: Data, named name: String) { attached.append(name) }

  func auditIssues() throws -> [FlowManifest.AuditIssue] {
    events.append("audit")
    return try audit.get()
  }

  func elementTree() throws -> UIElementNode {
    events.append("coverage")
    return tree
  }

  func report(_ failure: StepFailure) {
    events.append("report")
    reported.append(failure)
    recorder.record(failure)
  }

  func isSkip(_ error: any Error) -> Bool { error is XCTSkip }
}

private struct Boom: Error, LocalizedError {
  var errorDescription: String? { "boom" }
}

@MainActor
@Suite("FlowSequencer", TestTimeLimit.quick)
struct FlowSequencerTests {
  private static let header = FlowHeader(
    app: "Memoir", flowID: "memoir.sample", title: "Sample", checklist: [], tags: [], scenario: nil, device: UITestDevice(kind: .phone, model: "iPhone 17", os: "iOS 27.2"),
    testIdentifier: "Flows/testShouldWalk()", runID: nil)

  private final class Clock {
    var seconds: Double = 0
    func now() -> Date {
      seconds += 1
      return Date(timeIntervalSince1970: seconds)
    }
  }

  @MainActor
  private struct Harness {
    let recorder: FlowRecorder
    let driver: FakeDriver
    let clock = Clock()

    func run(_ steps: [SequencedStep], audit: AuditPolicy = .report, exemptions: [CoverageExemption] = []) -> (any Error)? {
      FlowSequencer(flowID: "memoir.sample", steps: steps, recorder: recorder, driver: driver, auditPolicy: audit, exemptions: exemptions, now: clock.now).run()
    }

    func manifest() -> FlowManifest { recorder.manifest(endedAt: Date(timeIntervalSince1970: 100)) }
  }

  private static func harness(steps: Int) -> Harness {
    let plans = (1...steps).map { StepPlan(title: "Step \($0)", expected: "Expected \($0)") }
    let recorder = FlowRecorder(header: header, steps: plans, startedAt: Date(timeIntervalSince1970: 0))
    return Harness(recorder: recorder, driver: FakeDriver(recorder: recorder))
  }

  private static func step(
    _ index: Int, audit: StepAudit = .inherit, screenshot: StepScreenshot = .app, exemptions: [CoverageExemption] = [], body: @escaping @MainActor () throws -> Void = {}
  ) -> SequencedStep {
    SequencedStep(
      plan: StepPlan(title: "Step \(index)", expected: "Expected \(index)"), audit: audit, screenshot: screenshot, exemptions: exemptions, file: "/repo/Flows.swift",
      line: index * 10, body: body)
  }

  @Test("should launch, then run each step in its activity with a screenshot, audit and identifier check")
  func shouldRunEachStepInOrder() {
    let harness = Self.harness(steps: 2)
    var ran: [Int] = []
    #expect(harness.run([Self.step(1) { ran.append(1) }, Self.step(2) { ran.append(2) }]) == nil)
    #expect(ran == [1, 2])
    #expect(
      harness.driver.events == [
        "launch", "activity 01 Step 1", "screenshot", "audit", "coverage", "activity 02 Step 2", "screenshot", "audit", "coverage",
      ])
    #expect(harness.driver.attached == ["memoir.sample/01-step-1.png", "memoir.sample/02-step-2.png"])
    let manifest = harness.manifest()
    #expect(manifest.outcome == .passed)
    #expect(manifest.steps.map(\.screenshot) == ["memoir.sample/01-step-1.png", "memoir.sample/02-step-2.png"])
    #expect(manifest.steps.map(\.offsetStart) == [1, 3])
    #expect(manifest.steps.map(\.offsetEnd) == [2, 4])
  }

  @Test("should note a relaunch the driver reports and nothing otherwise")
  func shouldNoteLaunchRetry() {
    let quiet = Self.harness(steps: 1)
    _ = quiet.run([Self.step(1)])
    #expect(quiet.manifest().notes == nil)
    let retried = Self.harness(steps: 1)
    retried.driver.launchRetries = true
    _ = retried.run([Self.step(1)])
    #expect(retried.manifest().notes == ["Relaunched once: the tab bar came up without its identifiers (F-launch-tab-ids)."])
    #expect(retried.manifest().outcome == .passed)
  }

  @Test("should screenshot a failing step, skip its audit and identifier check, and never run the steps after it")
  func shouldStopAfterFailingStep() {
    let harness = Self.harness(steps: 3)
    var ran: [Int] = []
    _ = harness.run([Self.step(1) { ran.append(1) }, Self.step(2) { throw Boom() }, Self.step(3) { ran.append(3) }])
    #expect(ran == [1])
    #expect(harness.driver.events.suffix(3) == ["activity 02 Step 2", "screenshot", "report"])
    #expect(harness.driver.reported == [StepFailure(message: "boom", filePath: "/repo/Flows.swift", line: 20)])
    let manifest = harness.manifest()
    #expect(manifest.outcome == .failed)
    #expect(manifest.steps.map(\.outcome) == [.passed, .failed, .skipped])
    #expect(manifest.steps[1].failure == FlowManifest.Failure(message: "boom", file: "Flows.swift", line: 20))
    #expect(manifest.steps[1].screenshot == "memoir.sample/02-step-2.png")
  }

  @Test("should record a helper's failure at the flow line that called it")
  func shouldRecordHelperFailureAtCallingLine() {
    let harness = Self.harness(steps: 1)
    _ = harness.run([
      Self.step(1) { throw FlowStepError(.elementMissing(identifier: "memoir.today", timeout: 30, onScreen: ["memoir.a"]), file: "/repo/Today.swift", line: 42) }
    ])
    let failure = harness.manifest().steps[0].failure
    #expect(failure?.file == "Today.swift")
    #expect(failure?.line == 42)
    #expect(failure?.message == "“memoir.today” did not appear within 30 s. On screen: memoir.a.")
  }

  @Test("should record a located flow failure at its own file and line")
  func shouldRecordLocatedFailureAtItsOwnLocation() {
    let harness = Self.harness(steps: 1)
    _ = harness.run([Self.step(1) { throw FlowExpectationFailure("Expected 3 rows, found 2", file: "/repo/Helpers.swift", line: 77) }])
    let failure = harness.manifest().steps[0].failure
    #expect(failure == FlowManifest.Failure(message: "Expected 3 rows, found 2", file: "Helpers.swift", line: 77))
    #expect(harness.driver.reported == [StepFailure(message: "Expected 3 rows, found 2", filePath: "/repo/Helpers.swift", line: 77)])
  }

  @Test("should put a launch failure on the first step and run no step")
  func shouldPutLaunchFailureOnFirstStep() {
    let harness = Self.harness(steps: 2)
    harness.driver.launchFailure = StepFailure(message: "Failed to launch", filePath: nil, line: nil)
    var ran = false
    _ = harness.run([Self.step(1) { ran = true }, Self.step(2)])
    #expect(!ran)
    #expect(harness.driver.events == ["launch"])
    #expect(harness.manifest().steps.map(\.outcome) == [.failed, .skipped])
  }

  @Test("should return a step's skip for XCTest and skip the rest without a screenshot")
  func shouldReturnStepSkip() {
    let harness = Self.harness(steps: 2)
    let skip = harness.run([Self.step(1) { throw XCTSkip("phone only") }, Self.step(2)])
    #expect(skip is XCTSkip)
    #expect(!harness.driver.events.contains("screenshot"))
    let manifest = harness.manifest()
    #expect(manifest.outcome == .skipped)
    #expect(manifest.steps.map(\.outcome) == [.skipped, .skipped])
    #expect(harness.driver.reported.isEmpty)
  }

  @Test("should report audit issues without failing by default")
  func shouldReportAuditIssuesWithoutFailing() {
    let harness = Self.harness(steps: 1)
    harness.driver.audit = .success([FlowManifest.AuditIssue(kind: "contrast", description: "Low contrast", element: "memoir.a")])
    _ = harness.run([Self.step(1)])
    let manifest = harness.manifest()
    #expect(manifest.outcome == .passed)
    #expect(manifest.steps[0].audit.map(\.kind) == ["contrast"])
  }

  @Test("should fail on audit issues when the flow opts in")
  func shouldFailOnAuditIssuesWhenOptedIn() {
    let harness = Self.harness(steps: 1)
    harness.driver.audit = .success([FlowManifest.AuditIssue(kind: "contrast", description: "Low contrast", element: nil)])
    _ = harness.run([Self.step(1)], audit: .fail)
    let step = harness.manifest().steps[0]
    #expect(step.outcome == .failed)
    #expect(step.failure?.message == "The accessibility audit found 1 issue(s): contrast: Low contrast")
    #expect(step.failure?.line == 10)
  }

  @Test("should note an audit that could not run without failing the step")
  func shouldNoteAuditThatCouldNotRun() {
    let harness = Self.harness(steps: 1)
    harness.driver.audit = .failure(Boom())
    _ = harness.run([Self.step(1)])
    let step = harness.manifest().steps[0]
    #expect(step.outcome == .passed)
    #expect(step.audit.map(\.kind) == [FlowSequencer.auditUnavailableKind])
  }

  @Test("should fail a step whose screen has controls without identifiers and list them")
  func shouldFailStepWithMissingIdentifiers() {
    let harness = Self.harness(steps: 2)
    harness.driver.tree = UIElementNode(
      role: .application, frame: CGRect(x: 0, y: 0, width: 400, height: 800),
      children: [
        UIElementNode(role: .button, label: "Done", frame: CGRect(x: 10, y: 10, width: 40, height: 20)),
        UIElementNode(role: .button, identifier: "memoir.ok", label: "OK", frame: CGRect(x: 10, y: 40, width: 40, height: 20)),
      ])
    _ = harness.run([Self.step(1), Self.step(2)])
    let manifest = harness.manifest()
    #expect(manifest.steps.map(\.outcome) == [.failed, .skipped])
    #expect(manifest.steps[0].missingIdentifiers == ["Button “Done”"])
    #expect(manifest.steps[0].failure?.message == "1 element(s) on screen have no accessibility identifier: Button “Done”")
  }

  @Test("should apply the flow's and the step's coverage exemptions")
  func shouldApplyCoverageExemptions() {
    let harness = Self.harness(steps: 1)
    harness.driver.tree = UIElementNode(
      role: .application, frame: CGRect(x: 0, y: 0, width: 400, height: 800),
      children: [
        UIElementNode(role: .button, label: "Done", frame: CGRect(x: 10, y: 10, width: 40, height: 20)),
        UIElementNode(role: .link, label: "Help", frame: CGRect(x: 10, y: 40, width: 40, height: 20)),
      ])
    _ = harness.run([Self.step(1, exemptions: [.role(.link)])], exemptions: [.label("Done")])
    #expect(harness.manifest().outcome == .passed)
  }

  @Test("should record a failure XCTest reports during a step once")
  func shouldRecordReportedFailureOnce() {
    let harness = Self.harness(steps: 1)
    _ = harness.run([Self.step(1) { throw Boom() }])
    #expect(harness.driver.reported.count == 1)
    #expect(harness.manifest().steps[0].failure?.message == "boom")
  }

  @Test("should screenshot a step that failed an XCTest assertion without throwing")
  func shouldScreenshotStepThatFailedAnAssertion() {
    let harness = Self.harness(steps: 2)
    let recorder = harness.recorder
    _ = harness.run([Self.step(1) { recorder.record(StepFailure(message: "XCTAssertTrue failed", filePath: "/repo/Flows.swift", line: 3)) }, Self.step(2)])
    #expect(harness.driver.events == ["launch", "activity 01 Step 1", "screenshot"])
    let manifest = harness.manifest()
    #expect(manifest.steps.map(\.outcome) == [.failed, .skipped])
    #expect(manifest.steps[0].screenshot == "memoir.sample/01-step-1.png")
  }

  @Test("should never call the audit for a step that skips it, and record no issues")
  func shouldNeverAuditStepThatSkipsIt() {
    let harness = Self.harness(steps: 2)
    harness.driver.audit = .success([FlowManifest.AuditIssue(kind: "contrast", description: "Low contrast", element: nil)])
    _ = harness.run([Self.step(1, audit: .skip), Self.step(2)], audit: .fail)
    #expect(
      harness.driver.events == ["launch", "activity 01 Step 1", "screenshot", "coverage", "activity 02 Step 2", "screenshot", "audit", "report", "coverage"])
    let manifest = harness.manifest()
    #expect(manifest.steps[0].audit.isEmpty)
    #expect(manifest.steps.map(\.outcome) == [.passed, .failed])
  }

  @Test("should audit only the steps that ask when the flow skips audits")
  func shouldAuditOnlyStepsThatAsk() {
    let harness = Self.harness(steps: 3)
    harness.driver.audit = .success([FlowManifest.AuditIssue(kind: "contrast", description: "Low contrast", element: nil)])
    _ = harness.run([Self.step(1), Self.step(2, audit: .report), Self.step(3, audit: .inherit)], audit: .skip)
    #expect(harness.driver.events.filter { $0 == "audit" }.count == 1)
    let manifest = harness.manifest()
    #expect(manifest.outcome == .passed)
    #expect(manifest.steps.map(\.audit.count) == [0, 1, 0])
  }

  @Test("should resolve a step's audit against the flow's")
  func shouldResolveStepAudit() {
    for flow in [AuditPolicy.skip, .report, .fail] {
      #expect(FlowSequencer.resolvedAudit(.inherit, flow: flow) == flow)
      #expect(FlowSequencer.resolvedAudit(.skip, flow: flow) == .skip)
      #expect(FlowSequencer.resolvedAudit(.report, flow: flow) == .report)
      #expect(FlowSequencer.resolvedAudit(.fail, flow: flow) == .fail)
    }
  }

  @Test("should hand each step's screenshot target to the driver")
  func shouldHandScreenshotTargetToDriver() {
    let harness = Self.harness(steps: 3)
    _ = harness.run([Self.step(1), Self.step(2, screenshot: .window("memoir.settings")), Self.step(3, screenshot: .element("memoir.money.popover"))])
    #expect(harness.driver.targets == [.app, .window("memoir.settings"), .element("memoir.money.popover")])
  }

  @Test("should record a step without a screenshot when its target is gone")
  func shouldRecordStepWithoutScreenshot() {
    let harness = Self.harness(steps: 1)
    harness.driver.screenshot = nil
    _ = harness.run([Self.step(1)])
    #expect(harness.manifest().steps[0].screenshot == nil)
    #expect(harness.driver.attached.isEmpty)
  }
}
