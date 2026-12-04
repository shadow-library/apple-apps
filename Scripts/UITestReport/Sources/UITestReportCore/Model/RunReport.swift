import Foundation

/// The run's merged `manifest.json`, which later runs compare against. A field added within a schema version decodes as optional with a default;
/// any other change of shape raises `currentSchemaVersion`, and `ReportBuilder` rebuilds an older baseline from its run directory before comparing.
public struct RunReport: Codable, Equatable, Sendable {
  public static let currentSchemaVersion = 1
  public static let fileName = "manifest.json"

  public struct Git: Codable, Equatable, Sendable {
    public var sha: String?
    public var dirty: Bool
  }

  public var schemaVersion: Int
  public var app: String
  public var runID: String
  public var git: Git
  public var xcodeVersion: String?
  public var macOSVersion: String?
  public var startedAt: Date?
  public var endedAt: Date?
  public var sync: String
  public var flowsFilter: [String]
  public var appearance: String?
  public var contentSize: String?
  public var setupFailure: String?
  public var interrupted: Bool
  public var devices: [DeviceReport]
  public var comparison: Comparison

  public init(
    app: String, runID: String, git: Git, xcodeVersion: String?, macOSVersion: String?, startedAt: Date?, endedAt: Date?, sync: String, flowsFilter: [String],
    setupFailure: String?, interrupted: Bool = false, appearance: String? = nil, contentSize: String? = nil, devices: [DeviceReport], comparison: Comparison
  ) {
    self.schemaVersion = Self.currentSchemaVersion
    self.app = app
    self.runID = runID
    self.git = git
    self.xcodeVersion = xcodeVersion
    self.macOSVersion = macOSVersion
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.sync = sync
    self.flowsFilter = flowsFilter
    self.appearance = appearance
    self.contentSize = contentSize
    self.setupFailure = setupFailure
    self.interrupted = interrupted
    self.devices = devices
    self.comparison = comparison
  }

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, app, runID, git, xcodeVersion, macOSVersion, startedAt, endedAt, sync, flowsFilter, appearance, contentSize, setupFailure, interrupted, devices
    case comparison
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    app = try container.decode(String.self, forKey: .app)
    runID = try container.decode(String.self, forKey: .runID)
    git = try container.decode(Git.self, forKey: .git)
    xcodeVersion = try container.decodeIfPresent(String.self, forKey: .xcodeVersion)
    macOSVersion = try container.decodeIfPresent(String.self, forKey: .macOSVersion)
    startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
    endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
    sync = try container.decode(String.self, forKey: .sync)
    flowsFilter = try container.decode([String].self, forKey: .flowsFilter)
    appearance = try container.decodeIfPresent(String.self, forKey: .appearance)
    contentSize = try container.decodeIfPresent(String.self, forKey: .contentSize)
    setupFailure = try container.decodeIfPresent(String.self, forKey: .setupFailure)
    interrupted = try container.decodeIfPresent(Bool.self, forKey: .interrupted) ?? false
    devices = try container.decode([DeviceReport].self, forKey: .devices)
    comparison = try container.decode(Comparison.self, forKey: .comparison)
  }

  public var duration: TimeInterval? {
    guard let startedAt, let endedAt else { return nil }
    return endedAt.timeIntervalSince(startedAt)
  }

  public func device(_ kind: DeviceKind) -> DeviceReport? { devices.first { $0.kind == kind } }

  /// QA-043: how often the tab bar came up without its identifiers, so a run shows the fault's rate rather than one note per flow.
  public var tabIdentifierRelaunches: Int {
    devices.flatMap(\.flows).filter { flow in flow.notes.contains { $0.contains(Self.tabIdentifierFault) } }.count
  }

  static let tabIdentifierFault = "(F-launch-tab-ids)"

  /// Only a whole run that passed can become an app's first accepted run: it got through setup, was not interrupted, ran every flow (no `--flows`) and
  /// has results from every device it asked for, none of them failed. A one-flow or failing run as the baseline makes every later comparison meaningless.
  public var canBecomeFirstBaseline: Bool {
    setupFailure == nil && !interrupted && flowsFilter.isEmpty && !devices.isEmpty && devices.allSatisfy { $0.status.hasResults && $0.counts.failed == 0 }
  }

  public func jsonData() throws(ReportError) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    do {
      return try encoder.encode(self)
    } catch {
      throw .unreadableRunReport(String(describing: error))
    }
  }

  public static func decode(_ data: Data) throws(ReportError) -> RunReport {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let report: RunReport
    do {
      report = try decoder.decode(RunReport.self, from: data)
    } catch {
      throw .unreadableRunReport(String(describing: error))
    }
    guard report.schemaVersion == currentSchemaVersion else { throw .unsupportedRunReportVersion(report.schemaVersion) }
    return report
  }
}

public enum DeviceStatus: Codable, Equatable, Sendable {
  case completed
  case noResults(reason: String)
  case timedOut
  case interrupted
  case notStarted(reason: String?)

  public var hasResults: Bool { self == .completed }
}

public struct OutcomeCounts: Codable, Equatable, Sendable {
  public var passed = 0
  public var failed = 0
  public var skipped = 0

  public init(passed: Int = 0, failed: Int = 0, skipped: Int = 0) {
    self.passed = passed
    self.failed = failed
    self.skipped = skipped
  }

  public init(_ flows: [FlowReport]) {
    for flow in flows {
      switch flow.outcome {
      case .passed, .expectedFailure: passed += 1
      case .failed, .unknown: failed += 1
      case .skipped: skipped += 1
      }
    }
  }
}

public struct DeviceReport: Codable, Equatable, Sendable {
  public var kind: DeviceKind
  public var status: DeviceStatus
  public var exitCode: Int32?
  public var log: String?
  public var model: String?
  public var os: String?
  public var videoWithheld: Bool
  public var warnings: [String]
  public var flows: [FlowReport]

  public init(
    kind: DeviceKind, status: DeviceStatus, exitCode: Int32?, log: String?, model: String?, os: String?, videoWithheld: Bool = false, warnings: [String] = [],
    flows: [FlowReport]
  ) {
    self.kind = kind
    self.status = status
    self.exitCode = exitCode
    self.log = log
    self.model = model
    self.os = os
    self.videoWithheld = videoWithheld
    self.warnings = warnings
    self.flows = flows
  }

  public var counts: OutcomeCounts { OutcomeCounts(flows) }

  public func flow(_ key: String) -> FlowReport? { flows.first { $0.key == key } }
}

public struct FailureReport: Codable, Equatable, Sendable {
  public var message: String
  public var file: String?
  public var line: Int?

  public init(message: String, file: String?, line: Int?) {
    self.message = message
    self.file = file
    self.line = line
  }

  public var location: String? {
    guard let file else { return nil }
    guard let line else { return file }
    return "\(file):\(line)"
  }
}

public struct VideoReport: Codable, Equatable, Sendable {
  public var path: String
  public var startedAt: Date?

  public init(path: String, startedAt: Date?) {
    self.path = path
    self.startedAt = startedAt
  }
}

public struct VideoSeek: Codable, Equatable, Sendable {
  public var video: Int
  public var seconds: Double

  public init(video: Int, seconds: Double) {
    self.video = video
    self.seconds = seconds
  }
}

public struct StepReport: Codable, Equatable, Sendable {
  public var index: Int
  public var title: String
  public var expected: String
  public var outcome: Outcome
  public var failure: FailureReport?
  public var audit: [FlowManifestRecord.AuditIssue]
  public var missingIdentifiers: [String]
  public var screenshot: String?
  public var seek: VideoSeek?

  public init(
    index: Int, title: String, expected: String, outcome: Outcome, failure: FailureReport? = nil, audit: [FlowManifestRecord.AuditIssue] = [],
    missingIdentifiers: [String] = [], screenshot: String? = nil, seek: VideoSeek? = nil
  ) {
    self.index = index
    self.title = title
    self.expected = expected
    self.outcome = outcome
    self.failure = failure
    self.audit = audit
    self.missingIdentifiers = missingIdentifiers
    self.screenshot = screenshot
    self.seek = seek
  }

  public var reviewKey: String { "\(index)-\(title)" }
}

public struct FlowReport: Codable, Equatable, Sendable {
  /// The flow id, or `test:<identifier>` for a test that attached no flow manifest; unique per device.
  public var key: String
  public var flowID: String?
  public var title: String
  public var testIdentifier: String?
  public var outcome: Outcome
  public var durationSeconds: Double?
  public var tags: [String]
  public var checklist: [String]
  public var scenario: String?
  public var failures: [FailureReport]
  public var skipMessage: String?
  public var notes: [String]
  public var steps: [StepReport]
  public var videos: [VideoReport]

  public init(
    key: String, flowID: String?, title: String, testIdentifier: String?, outcome: Outcome, durationSeconds: Double? = nil, tags: [String] = [], checklist: [String] = [],
    scenario: String? = nil, failures: [FailureReport] = [], skipMessage: String? = nil, notes: [String] = [], steps: [StepReport] = [],
    videos: [VideoReport] = []
  ) {
    self.key = key
    self.flowID = flowID
    self.title = title
    self.testIdentifier = testIdentifier
    self.outcome = outcome
    self.durationSeconds = durationSeconds
    self.tags = tags
    self.checklist = checklist
    self.scenario = scenario
    self.failures = failures
    self.skipMessage = skipMessage
    self.notes = notes
    self.steps = steps
    self.videos = videos
  }

  public var hasManifest: Bool { flowID != nil }
}

public enum Comparison: Codable, Equatable, Sendable {
  case none(reason: String)
  case isBaseline
  case against(BaselineComparison)

  public var baselineRunID: String? {
    guard case .against(let comparison) = self else { return nil }
    return comparison.runID
  }
}
