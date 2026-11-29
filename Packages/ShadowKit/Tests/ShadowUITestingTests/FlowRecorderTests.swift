import Foundation
import Testing

@testable import ShadowUITesting

@Suite("FlowRecorder", TestTimeLimit.quick)
struct FlowRecorderTests {
  static let started = Date(timeIntervalSince1970: 1_795_689_300)
  static let header = FlowHeader(
    app: "Memoir", flowID: "memoir.sample", title: "Sample", checklist: ["1.1"], tags: ["t"], scenario: "fresh",
    device: UITestDevice(kind: .mac, model: "Mac16,10", os: "macOS 27.2.1"), testIdentifier: "Flows/testShouldWalk()", runID: "r1")
  static let plans = [StepPlan(title: "One", expected: "1"), StepPlan(title: "Two", expected: "2"), StepPlan(title: "Three", expected: "3")]

  private static func recorder() -> FlowRecorder { FlowRecorder(header: header, steps: plans, startedAt: started) }
  private static func at(_ seconds: Double) -> Date { started.addingTimeInterval(seconds) }
  private static let failure = StepFailure(message: "boom", filePath: "/Users/someone/repo/Flows.swift", line: 7)

  @Test("should pass every step that ends without a failure, with offsets from the flow's start")
  func shouldPassEveryStepWithOffsets() {
    let recorder = Self.recorder()
    for (index, start) in [1.2345, 3.0, 5.5].enumerated() {
      recorder.begin(step: index, at: Self.at(start))
      recorder.end(at: Self.at(start + 1.0004))
    }
    let manifest = recorder.manifest(endedAt: Self.at(9))
    #expect(manifest.outcome == .passed)
    #expect(manifest.steps.map(\.index) == [1, 2, 3])
    #expect(manifest.steps.map(\.title) == ["One", "Two", "Three"])
    #expect(manifest.steps.map(\.outcome) == [.passed, .passed, .passed])
    #expect(manifest.steps[0].offsetStart == 1.235)
    #expect(manifest.steps[0].offsetEnd == 2.235)
    #expect(manifest.steps[2].startedAt == Self.at(5.5))
    #expect(manifest.endedAt == Self.at(9))
    #expect(manifest.flowID == "memoir.sample" && manifest.runID == "r1" && manifest.scenario == "fresh")
  }

  @Test("should fail the running step, keep only its first failure and skip the steps after it")
  func shouldFailRunningStepAndSkipTheRest() {
    let recorder = Self.recorder()
    recorder.begin(step: 0, at: Self.at(1))
    recorder.end(at: Self.at(2))
    recorder.begin(step: 1, at: Self.at(2))
    recorder.record(Self.failure)
    recorder.record(StepFailure(message: "later", filePath: nil, line: nil))
    recorder.recordScreenshot("memoir.sample/02-two.png")
    #expect(recorder.runningStepHasStopped)
    #expect(!recorder.shouldContinue)
    recorder.end(at: Self.at(4))
    recorder.begin(step: 2, at: Self.at(5))
    let manifest = recorder.manifest(endedAt: Self.at(6))
    #expect(manifest.outcome == .failed)
    #expect(manifest.steps.map(\.outcome) == [.passed, .failed, .skipped])
    #expect(manifest.steps[1].failure == FlowManifest.Failure(message: "boom", file: "Flows.swift", line: 7))
    #expect(manifest.steps[1].screenshot == "memoir.sample/02-two.png")
    #expect(manifest.steps[2].startedAt == nil && manifest.steps[2].offsetStart == nil && manifest.steps[2].failure == nil)
  }

  @Test("should put a failure outside every step on the next step to run")
  func shouldPutFailureOutsideStepsOnNextStep() {
    let recorder = Self.recorder()
    recorder.record(StepFailure(message: "Failed to launch", filePath: nil, line: nil))
    #expect(!recorder.shouldContinue)
    let manifest = recorder.manifest(endedAt: Self.at(1))
    #expect(manifest.outcome == .failed)
    #expect(manifest.steps.map(\.outcome) == [.failed, .skipped, .skipped])
    #expect(manifest.steps[0].failure?.message == "Failed to launch")
    #expect(manifest.steps[0].startedAt == nil)
  }

  @Test("should fail the flow for a failure after every step has finished")
  func shouldFailFlowForLateFailure() {
    let recorder = Self.recorder()
    for index in 0..<3 {
      recorder.begin(step: index, at: Self.at(Double(index)))
      recorder.end(at: Self.at(Double(index) + 0.5))
    }
    recorder.record(Self.failure)
    let manifest = recorder.manifest(endedAt: Self.at(4))
    #expect(manifest.outcome == .failed)
    #expect(manifest.steps.map(\.outcome) == [.passed, .passed, .passed])
  }

  @Test("should not move a second out-of-step failure onto a later step")
  func shouldNotMoveSecondFailureOntoLaterStep() {
    let recorder = Self.recorder()
    recorder.begin(step: 0, at: Self.at(1))
    recorder.record(Self.failure)
    recorder.end(at: Self.at(2))
    recorder.record(StepFailure(message: "the thrown error, again", filePath: nil, line: nil))
    let manifest = recorder.manifest(endedAt: Self.at(3))
    #expect(manifest.steps.map(\.outcome) == [.failed, .skipped, .skipped])
    #expect(manifest.steps[1].failure == nil)
  }

  @Test("should fail a step still running at teardown")
  func shouldFailStepStillRunningAtTeardown() {
    let recorder = Self.recorder()
    recorder.begin(step: 0, at: Self.at(1))
    let manifest = recorder.manifest(endedAt: Self.at(3))
    #expect(manifest.outcome == .failed)
    #expect(manifest.steps[0].outcome == .failed)
    #expect(manifest.steps[0].failure?.message == FlowRecorder.unfinishedMessage)
    #expect(manifest.steps[0].endedAt == Self.at(3))
    #expect(manifest.steps[0].offsetEnd == 3)
  }

  @Test("should skip the flow when a step skips")
  func shouldSkipFlowWhenStepSkips() {
    let recorder = Self.recorder()
    recorder.begin(step: 0, at: Self.at(1))
    recorder.end(at: Self.at(2))
    recorder.begin(step: 1, at: Self.at(2))
    recorder.recordSkip("not on this device")
    #expect(!recorder.shouldContinue)
    recorder.end(at: Self.at(3))
    let manifest = recorder.manifest(endedAt: Self.at(4))
    #expect(manifest.outcome == .skipped)
    #expect(manifest.steps.map(\.outcome) == [.passed, .skipped, .skipped])
  }

  @Test("should skip every step of a flow skipped before it starts")
  func shouldSkipEveryStepOfFlowSkippedBeforeStart() {
    let recorder = Self.recorder()
    recorder.skipAll("phone only")
    let manifest = recorder.manifest(endedAt: Self.at(0))
    #expect(manifest.outcome == .skipped)
    #expect(manifest.steps.allSatisfy { $0.outcome == .skipped && $0.startedAt == nil })
  }

  @Test("should count a flow cut short with nothing failed or skipped as failed")
  func shouldCountFlowCutShortAsFailed() {
    let recorder = Self.recorder()
    recorder.begin(step: 0, at: Self.at(1))
    recorder.end(at: Self.at(2))
    #expect(recorder.manifest(endedAt: Self.at(3)).outcome == .failed)
  }

  @Test("should keep audit issues, missing identifiers and rendezvous marks on the running step and flow")
  func shouldKeepStepDetails() {
    let recorder = Self.recorder()
    recorder.recordAudit([FlowManifest.AuditIssue(kind: "contrast", description: "ignored outside a step", element: nil)])
    recorder.begin(step: 0, at: Self.at(1))
    recorder.recordAudit([FlowManifest.AuditIssue(kind: "contrast", description: "Low contrast", element: "x")])
    recorder.recordMissingIdentifiers(["Button “Done”"])
    recorder.record(FlowManifest.RendezvousMark(marker: "mac:offline", at: Self.at(1.5)))
    recorder.end(at: Self.at(2))
    let manifest = recorder.manifest(endedAt: Self.at(3))
    #expect(manifest.steps[0].audit.map(\.description) == ["Low contrast"])
    #expect(manifest.steps[0].missingIdentifiers == ["Button “Done”"])
    #expect(manifest.rendezvous == [FlowManifest.RendezvousMark(marker: "mac:offline", at: Self.at(1.5))])
    #expect(manifest.steps[1].audit.isEmpty)
  }

  @Test("should ignore beginning a step out of turn")
  func shouldIgnoreBeginningStepOutOfTurn() {
    let recorder = Self.recorder()
    recorder.begin(step: 0, at: Self.at(1))
    recorder.begin(step: 1, at: Self.at(1.5))
    recorder.begin(step: 7, at: Self.at(1.5))
    recorder.end(at: Self.at(2))
    let manifest = recorder.manifest(endedAt: Self.at(3))
    #expect(manifest.steps[0].outcome == .passed)
    #expect(manifest.steps[1].startedAt == nil)
  }

  @Test("should name the running step in a launch retry note")
  func shouldNameRunningStepInLaunchRetryNote() {
    let recorder = Self.recorder()
    recorder.begin(step: 1, at: Self.at(1))
    recorder.recordLaunchRetry()
    recorder.end(at: Self.at(2))
    let manifest = recorder.manifest(endedAt: Self.at(3))
    #expect(manifest.notes == ["Relaunched once during step 2 \u{201C}Two\u{201D}: the tab bar came up without its identifiers (F-launch-tab-ids)."])
  }
}
