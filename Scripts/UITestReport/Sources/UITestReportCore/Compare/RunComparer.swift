import Foundation

/// Compares a run with its baseline (the accepted run, or `--against`). Screenshot changes are for review only and never touch an outcome.
public struct RunComparer: Sendable {
  public let currentDirectory: URL
  public let baselineDirectory: URL
  public let screenshots: any ScreenshotComparing

  public init(currentDirectory: URL, baselineDirectory: URL, screenshots: any ScreenshotComparing) {
    self.currentDirectory = currentDirectory
    self.baselineDirectory = baselineDirectory
    self.screenshots = screenshots
  }

  public func compare(current: RunReport, baseline: RunReport) -> BaselineComparison {
    let sets = FlowSetComparison(addedFlows: baseline.flowsFilter.isEmpty, removedFlows: current.flowsFilter.isEmpty)
    var changes: [FlowChange] = []
    var uncompared: [DeviceKind] = []
    for device in current.devices.sorted(by: { $0.kind < $1.kind }) {
      guard device.status.hasResults, let before = baseline.device(device.kind), before.status.hasResults else {
        uncompared.append(device.kind)
        continue
      }
      changes += compare(device: device, baseline: before, sets: sets)
    }
    return BaselineComparison(runID: baseline.runID, changes: changes, uncomparedDevices: uncompared, flowSets: sets)
  }

  private func compare(device: DeviceReport, baseline: DeviceReport, sets: FlowSetComparison) -> [FlowChange] {
    var changes: [FlowChange] = []
    var matched = Set<String>()
    for flow in device.flows {
      guard let before = Self.counterpart(of: flow, in: baseline, current: device, matched: matched) else {
        if sets.addedFlows { changes.append(FlowChange(device: device.kind, key: flow.key, title: flow.title, delta: .added)) }
        continue
      }
      matched.insert(before.key)
      let outcome = flow.outcome == before.outcome ? nil : OutcomeDelta(from: before.outcome, to: flow.outcome)
      let steps = flow.hasManifest && before.hasManifest ? compareSteps(flow, before, device: device.kind) : []
      guard outcome != nil || !steps.isEmpty else { continue }
      changes.append(FlowChange(device: device.kind, key: flow.key, title: flow.title, delta: .changed, outcome: outcome, steps: steps))
    }
    guard sets.removedFlows else { return changes }
    for flow in baseline.flows where !matched.contains(flow.key) {
      changes.append(FlowChange(device: device.kind, key: flow.key, title: flow.title, delta: .removed))
    }
    return changes
  }

  /// A flow whose test crashed before teardown attaches no manifest and is keyed by its test, so it is matched by test identifier too.
  static func counterpart(of flow: FlowReport, in baseline: DeviceReport, current: DeviceReport, matched: Set<String>) -> FlowReport? {
    if let same = baseline.flow(flow.key), !matched.contains(same.key) { return same }
    guard let test = flow.testIdentifier.map(TestIdentifier.normalized) else { return nil }
    return baseline.flows.first { candidate in
      !matched.contains(candidate.key) && current.flow(candidate.key) == nil && candidate.testIdentifier.map(TestIdentifier.normalized) == test
    }
  }

  private func compareSteps(_ flow: FlowReport, _ baseline: FlowReport, device: DeviceKind) -> [StepChange] {
    let previous = Self.keyed(baseline.steps)
    let currentKeys = Set(Self.keyed(flow.steps).map(\.key))
    var changes: [StepChange] = []
    for (key, step) in Self.keyed(flow.steps) {
      guard let before = previous.first(where: { $0.key == key })?.step else {
        changes.append(StepChange(index: step.index, title: step.title, expected: step.expected, deltas: [.added], screenshot: step.screenshot))
        continue
      }
      if let change = compareStep(step, before) { changes.append(change) }
    }
    for (key, step) in previous where !currentKeys.contains(key) {
      changes.append(StepChange(index: step.index, title: step.title, expected: step.expected, deltas: [.removed], baselineScreenshot: copyBaseline(step.screenshot)))
    }
    return changes
  }

  private func compareStep(_ step: StepReport, _ before: StepReport) -> StepChange? {
    var deltas: [StepDelta] = []
    if step.outcome != before.outcome { deltas.append(.outcome(OutcomeDelta(from: before.outcome, to: step.outcome))) }
    let now = Set(step.audit.map(Self.auditLine))
    let then = Set(before.audit.map(Self.auditLine))
    if now != then { deltas.append(.audit(added: now.subtracting(then).sorted(), removed: then.subtracting(now).sorted())) }
    var baselineScreenshot: String?
    var diffImage: String?
    switch (step.screenshot, before.screenshot) {
    case (let current?, let previous?):
      let diffPath = Self.derivedPath(current, under: "diff")
      switch screenshots.compare(
        current: currentDirectory.appending(path: current), baseline: baselineDirectory.appending(path: previous), diffOutput: currentDirectory.appending(path: diffPath))
      {
      case .matching: break
      case .changed(let fraction, let wroteDiff):
        deltas.append(.screenshot(.changed(fraction: fraction)))
        diffImage = wroteDiff ? diffPath : nil
      case .resized(let from, let to): deltas.append(.screenshot(.resized(from: from, to: to)))
      case .unreadable: deltas.append(.screenshot(.unreadable))
      }
      if !deltas.isEmpty { baselineScreenshot = copyBaseline(previous) }
    case (_?, nil): deltas.append(.screenshot(.added))
    case (nil, let previous?):
      deltas.append(.screenshot(.removed))
      baselineScreenshot = copyBaseline(previous)
    case (nil, nil): break
    }
    guard !deltas.isEmpty else { return nil }
    return StepChange(
      index: step.index, title: step.title, expected: step.expected, deltas: deltas, screenshot: step.screenshot, baselineScreenshot: baselineScreenshot, diffImage: diffImage)
  }

  private func copyBaseline(_ path: String?) -> String? {
    guard let path else { return nil }
    let source = baselineDirectory.appending(path: path)
    let copy = Self.derivedPath(path, under: "baseline")
    let destination = currentDirectory.appending(path: copy)
    let fileManager = FileManager.default
    guard fileManager.fileExists(atPath: source.path(percentEncoded: false)) else { return nil }
    try? fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fileManager.removeItem(at: destination)
    guard (try? fileManager.copyItem(at: source, to: destination)) != nil else { return nil }
    return copy
  }

  /// `shots/phone/flow/01-step.png` becomes `<folder>/phone/flow/01-step.png`.
  static func derivedPath(_ screenshot: String, under folder: String) -> String {
    let components = screenshot.split(separator: "/")
    let rest = components.first == "shots" ? components.dropFirst() : components[...]
    return ([folder] + rest.map(String.init)).joined(separator: "/")
  }

  static func auditLine(_ issue: FlowManifestRecord.AuditIssue) -> String {
    guard let element = issue.element, !element.isEmpty else { return "\(issue.kind): \(issue.description)" }
    return "\(issue.kind): \(issue.description) (\(element))"
  }

  /// Steps match by title, the n-th repeat of a title matching the n-th, so inserting a step does not shift every later one.
  static func keyed(_ steps: [StepReport]) -> [(key: String, step: StepReport)] {
    var seen: [String: Int] = [:]
    return steps.map { step in
      let count = seen[step.title, default: 0]
      seen[step.title] = count + 1
      return (key: "\(step.title)#\(count)", step: step)
    }
  }
}
