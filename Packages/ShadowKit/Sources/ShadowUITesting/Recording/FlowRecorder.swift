import Foundation
import Synchronization

struct StepFailure: Equatable, Sendable {
  let message: String
  let filePath: String?
  let line: Int?

  var manifestFailure: FlowManifest.Failure {
    FlowManifest.Failure(message: message, file: filePath.map { URL(filePath: $0).lastPathComponent }, line: line)
  }
}

struct FlowHeader: Equatable, Sendable {
  let app: String
  let flowID: String
  let title: String
  let checklist: [String]
  let tags: [String]
  let scenario: String?
  let device: UITestDevice
  let testIdentifier: String
  let runID: String?
}

struct StepPlan: Equatable, Sendable {
  let title: String
  let expected: String
}

/// The manifest as the flow runs. XCTest reports issues from any thread, so every change goes through one lock.
final class FlowRecorder: Sendable {
  static let unfinishedMessage = "The step did not finish."

  private enum Status {
    case pending
    case running
    case passed
    case failed
    case skipped
  }

  private struct StepState {
    let plan: StepPlan
    var status = Status.pending
    var failure: StepFailure?
    var skipReason: String?
    var startedAt: Date?
    var endedAt: Date?
    var screenshot: String?
    var audit: [FlowManifest.AuditIssue] = []
    var missingIdentifiers: [String] = []

    var hasStopped: Bool { failure != nil || skipReason != nil || status == .failed || status == .skipped }
  }

  private struct State {
    var steps: [StepState]
    var running: Int?
    var lateFailure = false
    var rendezvous: [FlowManifest.RendezvousMark] = []
    var notes: [String] = []

    var isStopped: Bool { lateFailure || steps.contains(where: \.hasStopped) }
  }

  let header: FlowHeader
  let startedAt: Date
  private let state: Mutex<State>

  init(header: FlowHeader, steps: [StepPlan], startedAt: Date) {
    self.header = header
    self.startedAt = startedAt
    state = Mutex(State(steps: steps.map { StepState(plan: $0) }))
  }

  var shouldContinue: Bool { state.withLock { !$0.isStopped } }

  var runningStepHasStopped: Bool {
    state.withLock { state in state.running.map { state.steps[$0].hasStopped } ?? true }
  }

  func begin(step index: Int, at instant: Date) {
    state.withLock { state in
      guard !state.isStopped, state.running == nil, state.steps.indices.contains(index), state.steps[index].status == .pending else { return }
      state.steps[index].status = .running
      state.steps[index].startedAt = instant
      state.running = index
    }
  }

  /// The first failure of a step is its cause, so later ones are dropped; one outside every step lands on the next step to run, which then never runs.
  func record(_ failure: StepFailure) {
    state.withLock { state in
      if let running = state.running {
        if state.steps[running].failure == nil { state.steps[running].failure = failure }
        return
      }
      guard !state.isStopped, let next = state.steps.firstIndex(where: { $0.status == .pending }) else {
        state.lateFailure = true
        return
      }
      state.steps[next].status = .failed
      state.steps[next].failure = failure
    }
  }

  func recordSkip(_ reason: String) {
    updateRunning { $0.skipReason = $0.skipReason ?? reason }
  }

  func recordScreenshot(_ name: String) {
    updateRunning { $0.screenshot = name }
  }

  func recordAudit(_ issues: [FlowManifest.AuditIssue]) {
    updateRunning { $0.audit = issues }
  }

  func recordMissingIdentifiers(_ descriptions: [String]) {
    updateRunning { $0.missingIdentifiers = descriptions }
  }

  func record(_ mark: FlowManifest.RendezvousMark) {
    state.withLock { $0.rendezvous.append(mark) }
  }

  func recordLaunchRetry() {
    state.withLock { state in
      var location = ""
      if let running = state.running { location = " during step \(running + 1) \u{201C}\(state.steps[running].plan.title)\u{201D}" }
      state.notes.append("Relaunched once\(location): \(LaunchHealth.tabBarWithoutIdentifiersNote)")
    }
  }

  func end(at instant: Date) {
    state.withLock { state in
      guard let running = state.running else { return }
      var step = state.steps[running]
      step.endedAt = instant
      step.status = step.failure != nil ? .failed : step.skipReason != nil ? .skipped : .passed
      state.steps[running] = step
      state.running = nil
    }
  }

  func skipAll(_ reason: String) {
    state.withLock { state in
      for index in state.steps.indices where state.steps[index].status == .pending {
        state.steps[index].status = .skipped
        state.steps[index].skipReason = reason
      }
    }
  }

  func manifest(endedAt: Date) -> FlowManifest {
    let snapshot = state.withLock { $0 }
    var steps: [FlowManifest.Step] = []
    for (offset, step) in snapshot.steps.enumerated() {
      let outcome: FlowManifest.Outcome
      var failure = step.failure
      switch step.status {
      case .passed: outcome = .passed
      case .failed: outcome = .failed
      case .skipped, .pending: outcome = .skipped
      case .running where step.failure == nil && step.skipReason != nil: outcome = .skipped
      case .running:
        outcome = .failed
        failure = failure ?? StepFailure(message: Self.unfinishedMessage, filePath: nil, line: nil)
      }
      let stepEnd = step.endedAt ?? (step.status == .running ? endedAt : nil)
      steps.append(
        FlowManifest.Step(
          index: offset + 1, title: step.plan.title, expected: step.plan.expected, outcome: outcome, failure: failure?.manifestFailure, startedAt: step.startedAt,
          endedAt: stepEnd, offsetStart: step.startedAt.map(offset(of:)), offsetEnd: stepEnd.map(offset(of:)), screenshot: step.screenshot, audit: step.audit,
          missingIdentifiers: step.missingIdentifiers))
    }
    return FlowManifest(
      app: header.app, flowID: header.flowID, title: header.title, checklist: header.checklist, tags: header.tags, scenario: header.scenario, device: header.device,
      testIdentifier: header.testIdentifier, runID: header.runID, startedAt: startedAt, endedAt: endedAt,
      outcome: Self.outcome(of: steps, explicitSkip: snapshot.steps.contains { $0.skipReason != nil }, lateFailure: snapshot.lateFailure), steps: steps,
      rendezvous: snapshot.rendezvous, notes: snapshot.notes.isEmpty ? nil : snapshot.notes)
  }

  /// A flow cut short with nothing failed or skipped on purpose did not pass, so it counts as failed.
  private static func outcome(of steps: [FlowManifest.Step], explicitSkip: Bool, lateFailure: Bool) -> FlowManifest.Outcome {
    if lateFailure || steps.contains(where: { $0.outcome == .failed }) { return .failed }
    if explicitSkip { return .skipped }
    return steps.allSatisfy { $0.outcome == .passed } ? .passed : .failed
  }

  private func offset(of instant: Date) -> Double { (instant.timeIntervalSince(startedAt) * 1000).rounded() / 1000 }

  private func updateRunning(_ change: (inout StepState) -> Void) {
    state.withLock { state in
      guard let running = state.running else { return }
      change(&state.steps[running])
    }
  }
}
