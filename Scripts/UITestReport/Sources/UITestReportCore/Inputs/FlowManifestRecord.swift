import Foundation

public enum Outcome: String, Codable, Sendable, CaseIterable {
  case passed
  case failed
  case skipped
  case expectedFailure = "expected-failure"
  case unknown
}

public enum DeviceKind: String, Codable, Sendable, CaseIterable, Comparable {
  case phone
  case pad
  case mac

  public static func < (lhs: DeviceKind, rhs: DeviceKind) -> Bool { lhs.order < rhs.order }

  private var order: Int {
    switch self {
    case .phone: 0
    case .pad: 1
    case .mac: 2
    }
  }

  public var displayName: String {
    switch self {
    case .phone: "iPhone"
    case .pad: "iPad"
    case .mac: "Mac"
    }
  }
}

/// ShadowUITesting's `FlowManifest` v1 (contract K2 with G1's deltas), read leniently so a newer writer's extra fields never break a report.
public struct FlowManifestRecord: Decodable, Equatable, Sendable {
  public static let attachmentName = "flow-manifest.json"
  public static let supportedSchemaVersion = 1

  public struct Device: Decodable, Equatable, Sendable {
    public var kind: DeviceKind
    public var model: String?
    public var os: String?
  }

  public struct Failure: Codable, Equatable, Sendable {
    public var message: String
    public var file: String?
    public var line: Int?

    public init(message: String, file: String?, line: Int?) {
      self.message = message
      self.file = file
      self.line = line
    }
  }

  public struct AuditIssue: Codable, Equatable, Hashable, Sendable {
    public var kind: String
    public var description: String
    public var element: String?

    public init(kind: String, description: String, element: String?) {
      self.kind = kind
      self.description = description
      self.element = element
    }
  }

  public struct Step: Decodable, Equatable, Sendable {
    public var index: Int
    public var title: String
    public var expected: String
    public var outcome: Outcome
    public var failure: Failure?
    public var startedAt: Date?
    public var endedAt: Date?
    public var offsetStart: Double?
    public var offsetEnd: Double?
    public var screenshot: String?
    public var audit: [AuditIssue]
    public var missingIdentifiers: [String]

    private enum CodingKeys: String, CodingKey {
      case index, title, expected, outcome, failure, startedAt, endedAt, offsetStart, offsetEnd, screenshot, audit, missingIdentifiers
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      index = try container.decode(Int.self, forKey: .index)
      title = try container.decode(String.self, forKey: .title)
      expected = try container.decodeIfPresent(String.self, forKey: .expected) ?? ""
      outcome = (try? container.decode(Outcome.self, forKey: .outcome)) ?? .unknown
      failure = try container.decodeIfPresent(Failure.self, forKey: .failure)
      startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
      endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
      offsetStart = try container.decodeIfPresent(Double.self, forKey: .offsetStart)
      offsetEnd = try container.decodeIfPresent(Double.self, forKey: .offsetEnd)
      screenshot = try container.decodeIfPresent(String.self, forKey: .screenshot)
      audit = try container.decodeIfPresent([AuditIssue].self, forKey: .audit) ?? []
      missingIdentifiers = try container.decodeIfPresent([String].self, forKey: .missingIdentifiers) ?? []
    }
  }

  public var schemaVersion: Int
  public var app: String
  public var flowID: String
  public var title: String
  public var checklist: [String]
  public var tags: [String]
  public var scenario: String?
  public var device: Device
  public var testIdentifier: String
  public var runID: String?
  public var startedAt: Date?
  public var endedAt: Date?
  public var outcome: Outcome
  public var steps: [Step]
  public var notes: [String]

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, app, flowID, title, checklist, tags, scenario, device, testIdentifier, runID, startedAt, endedAt, outcome, steps, notes
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
    app = try container.decode(String.self, forKey: .app)
    flowID = try container.decode(String.self, forKey: .flowID)
    title = try container.decode(String.self, forKey: .title)
    checklist = try container.decodeIfPresent([String].self, forKey: .checklist) ?? []
    tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
    scenario = try container.decodeIfPresent(String.self, forKey: .scenario)
    device = try container.decode(Device.self, forKey: .device)
    testIdentifier = try container.decode(String.self, forKey: .testIdentifier)
    runID = try container.decodeIfPresent(String.self, forKey: .runID)
    startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
    endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
    outcome = (try? container.decode(Outcome.self, forKey: .outcome)) ?? .unknown
    steps = try container.decodeIfPresent([Step].self, forKey: .steps) ?? []
    notes = try container.decodeIfPresent([String].self, forKey: .notes) ?? []
  }

  public static func decode(_ data: Data) throws(ReportError) -> FlowManifestRecord {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let manifest: FlowManifestRecord
    do {
      manifest = try decoder.decode(FlowManifestRecord.self, from: data)
    } catch {
      throw .unreadableFlowManifest(String(describing: error))
    }
    guard manifest.schemaVersion == supportedSchemaVersion else { throw .unsupportedFlowManifestVersion(manifest.schemaVersion) }
    return manifest
  }
}
