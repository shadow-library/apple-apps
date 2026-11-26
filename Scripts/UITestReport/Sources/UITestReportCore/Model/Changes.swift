import Foundation

public struct BaselineComparison: Codable, Equatable, Sendable {
  public var runID: String
  public var changes: [FlowChange]
  public var uncomparedDevices: [DeviceKind]
  public var flowSets: FlowSetComparison

  public init(runID: String, changes: [FlowChange], uncomparedDevices: [DeviceKind], flowSets: FlowSetComparison) {
    self.runID = runID
    self.changes = changes
    self.uncomparedDevices = uncomparedDevices
    self.flowSets = flowSets
  }

  private enum CodingKeys: String, CodingKey {
    case runID, changes, uncomparedDevices, flowSets
    case comparesFlowSets
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    runID = try container.decode(String.self, forKey: .runID)
    changes = try container.decode([FlowChange].self, forKey: .changes)
    uncomparedDevices = try container.decode([DeviceKind].self, forKey: .uncomparedDevices)
    if let flowSets = try container.decodeIfPresent(FlowSetComparison.self, forKey: .flowSets) {
      self.flowSets = flowSets
    } else {
      let both = try container.decodeIfPresent(Bool.self, forKey: .comparesFlowSets) ?? true
      flowSets = FlowSetComparison(addedFlows: both, removedFlows: both)
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(runID, forKey: .runID)
    try container.encode(changes, forKey: .changes)
    try container.encode(uncomparedDevices, forKey: .uncomparedDevices)
    try container.encode(flowSets, forKey: .flowSets)
  }
}

/// A flow filter makes a flow's absence meaningless on that side: the accepted run's filter hides added flows, this run's hides removed ones.
public struct FlowSetComparison: Codable, Equatable, Sendable {
  public var addedFlows: Bool
  public var removedFlows: Bool

  public init(addedFlows: Bool, removedFlows: Bool) {
    self.addedFlows = addedFlows
    self.removedFlows = removedFlows
  }

  public static let complete = FlowSetComparison(addedFlows: true, removedFlows: true)
}

public enum FlowDelta: String, Codable, Sendable {
  case added
  case removed
  case changed
}

public struct OutcomeDelta: Codable, Equatable, Sendable {
  public var from: Outcome
  public var to: Outcome

  public init(from: Outcome, to: Outcome) {
    self.from = from
    self.to = to
  }
}

public struct PixelSize: Codable, Equatable, Sendable, CustomStringConvertible {
  public var width: Int
  public var height: Int

  public init(width: Int, height: Int) {
    self.width = width
    self.height = height
  }

  public var description: String { "\(width)×\(height)" }
}

public enum ScreenshotDelta: Codable, Equatable, Sendable {
  case changed(fraction: Double)
  case resized(from: PixelSize, to: PixelSize)
  case added
  case removed
  case unreadable
}

public enum StepDelta: Codable, Equatable, Sendable {
  case added
  case removed
  case outcome(OutcomeDelta)
  case screenshot(ScreenshotDelta)
  case audit(added: [String], removed: [String])
}

public struct StepChange: Codable, Equatable, Sendable {
  public var index: Int
  public var title: String
  public var expected: String
  public var deltas: [StepDelta]
  public var screenshot: String?
  /// The accepted run's screenshot, copied into this run so the report survives that run's pruning.
  public var baselineScreenshot: String?
  public var diffImage: String?

  public init(
    index: Int, title: String, expected: String, deltas: [StepDelta], screenshot: String? = nil, baselineScreenshot: String? = nil, diffImage: String? = nil
  ) {
    self.index = index
    self.title = title
    self.expected = expected
    self.deltas = deltas
    self.screenshot = screenshot
    self.baselineScreenshot = baselineScreenshot
    self.diffImage = diffImage
  }
}

public struct FlowChange: Codable, Equatable, Sendable {
  public var device: DeviceKind
  public var key: String
  public var title: String
  public var delta: FlowDelta
  public var outcome: OutcomeDelta?
  public var steps: [StepChange]

  public init(device: DeviceKind, key: String, title: String, delta: FlowDelta, outcome: OutcomeDelta? = nil, steps: [StepChange] = []) {
    self.device = device
    self.key = key
    self.title = title
    self.delta = delta
    self.outcome = outcome
    self.steps = steps
  }
}
