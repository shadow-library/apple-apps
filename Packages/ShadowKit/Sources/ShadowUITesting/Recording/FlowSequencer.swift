import Foundation

/// A flow's audit for steps that inherit it; `skip` audits only the steps that ask for one.
public enum AuditPolicy: String, Sendable {
  case skip
  case report
  case fail
}

/// What a flow needs from XCTest and the app, kept behind a seam so the bookkeeping runs without launching anything.
@MainActor
protocol FlowDriver: AnyObject {
  /// True when the launch was repeated because the tab bar came up without its identifiers.
  func launch() -> Bool
  func runActivity(named name: String, _ body: () -> Void)
  func settledScreenshot(of target: StepScreenshot) -> Data?
  func attachScreenshot(_ png: Data, named name: String)
  func auditIssues() throws -> [FlowManifest.AuditIssue]
  func elementTree() throws -> UIElementNode
  /// Records the failure with XCTest, which reports it back through the recorder; the recorder keeps a step's first failure only.
  func report(_ failure: StepFailure)
  func isSkip(_ error: any Error) -> Bool
}

struct SequencedStep {
  let plan: StepPlan
  let audit: StepAudit
  let screenshot: StepScreenshot
  let exemptions: [CoverageExemption]
  let file: String
  let line: Int
  let body: @MainActor () throws -> Void
}

@MainActor
struct FlowSequencer {
  static let auditUnavailableKind = "audit-unavailable"

  let flowID: String
  let steps: [SequencedStep]
  let recorder: FlowRecorder
  let driver: any FlowDriver
  let auditPolicy: AuditPolicy
  let exemptions: [CoverageExemption]
  let now: () -> Date

  /// Returns the skip a step threw, which the caller rethrows so XCTest reports the test as skipped.
  func run() -> (any Error)? {
    if driver.launch() { recorder.recordLaunchRetry() }
    var skip: (any Error)?
    for (offset, step) in steps.enumerated() {
      guard recorder.shouldContinue else { break }
      recorder.begin(step: offset, at: now())
      driver.runActivity(named: FlowNaming.activityName(index: offset + 1, title: step.plan.title)) {
        skip = perform(step, index: offset + 1) ?? skip
      }
      recorder.end(at: now())
    }
    return skip
  }

  static func resolvedAudit(_ step: StepAudit, flow: AuditPolicy) -> AuditPolicy {
    switch step {
    case .inherit: flow
    case .skip: .skip
    case .report: .report
    case .fail: .fail
    }
  }

  /// A thrown failure is reported to XCTest only after the screenshot, so the shot shows the screen as it failed even if XCTest stops the test.
  private func perform(_ step: SequencedStep, index: Int) -> (any Error)? {
    var thrown: StepFailure?
    do {
      try step.body()
    } catch  where driver.isSkip(error) {
      recorder.recordSkip(String(describing: error))
      return error
    } catch {
      let failure = Self.failure(from: error, in: step)
      recorder.record(failure)
      thrown = failure
    }
    captureScreenshot(of: step, index: index)
    if let thrown { driver.report(thrown) }
    guard !recorder.runningStepHasStopped else { return nil }
    audit(step)
    checkCoverage(step)
    return nil
  }

  private func captureScreenshot(of step: SequencedStep, index: Int) {
    guard let png = driver.settledScreenshot(of: step.screenshot) else { return }
    let name = FlowNaming.screenshotName(flowID: flowID, index: index, title: step.plan.title)
    driver.attachScreenshot(png, named: name)
    recorder.recordScreenshot(name)
  }

  private func audit(_ step: SequencedStep) {
    let policy = Self.resolvedAudit(step.audit, flow: auditPolicy)
    guard policy != .skip else {
      recorder.recordAudit([])
      return
    }
    let issues: [FlowManifest.AuditIssue]
    do {
      issues = try driver.auditIssues()
    } catch {
      recorder.recordAudit([FlowManifest.AuditIssue(kind: Self.auditUnavailableKind, description: String(describing: error), element: nil)])
      if policy == .fail { fail(StepFailure(message: "The accessibility audit could not run: \(error)", filePath: step.file, line: step.line)) }
      return
    }
    recorder.recordAudit(issues)
    guard policy == .fail, !issues.isEmpty else { return }
    let summary = issues.map { "\($0.kind): \($0.description)" }.joined(separator: "; ")
    fail(StepFailure(message: "The accessibility audit found \(issues.count) issue(s): \(summary)", filePath: step.file, line: step.line))
  }

  private func checkCoverage(_ step: SequencedStep) {
    let tree: UIElementNode
    do {
      tree = try driver.elementTree()
    } catch {
      fail(StepFailure(message: FlowError.elementsUnreadable(String(describing: error)).errorDescription ?? "", filePath: step.file, line: step.line))
      return
    }
    let missing = IdentifierCoverage.missingIdentifiers(in: tree, exemptions: IdentifierCoverage.defaultExemptions + exemptions + step.exemptions)
    recorder.recordMissingIdentifiers(missing)
    guard !missing.isEmpty else { return }
    let message = "\(missing.count) element(s) on screen have no accessibility identifier: \(missing.joined(separator: ", "))"
    fail(StepFailure(message: message, filePath: step.file, line: step.line))
  }

  private func fail(_ failure: StepFailure) {
    recorder.record(failure)
    driver.report(failure)
  }

  static func failure(from error: any Error, in step: SequencedStep) -> StepFailure {
    if let located = error as? any LocatedFlowFailure { return StepFailure(message: located.message, filePath: located.file, line: located.line) }
    let message = (error as? any LocalizedError)?.errorDescription ?? String(describing: error)
    return StepFailure(message: message, filePath: step.file, line: step.line)
  }
}
