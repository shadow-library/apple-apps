import Foundation

public struct FlowManifest: Codable, Equatable, Sendable {
  public static let currentSchemaVersion = 1
  public static let attachmentName = "flow-manifest.json"

  public enum Outcome: String, Codable, Sendable {
    case passed
    case failed
    case skipped
  }

  public struct Failure: Codable, Equatable, Sendable {
    public var message: String
    /// The file's name only, so a report never carries a machine path.
    public var file: String?
    public var line: Int?

    public init(message: String, file: String?, line: Int?) {
      self.message = message
      self.file = file
      self.line = line
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(message, forKey: .message)
      try container.encode(file, forKey: .file)
      try container.encode(line, forKey: .line)
    }
  }

  public struct AuditIssue: Codable, Equatable, Sendable {
    public var kind: String
    public var description: String
    public var element: String?

    public init(kind: String, description: String, element: String?) {
      self.kind = kind
      self.description = description
      self.element = element
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(kind, forKey: .kind)
      try container.encode(description, forKey: .description)
      try container.encode(element, forKey: .element)
    }
  }

  public struct RendezvousMark: Codable, Equatable, Sendable {
    /// `<device kind>:<name>`, such as `phone:refund-written`.
    public var marker: String
    public var at: Date

    public init(marker: String, at: Date) {
      self.marker = marker
      self.at = at
    }
  }

  /// A step that never started (skipped after an earlier failure) has no instants or offsets.
  public struct Step: Codable, Equatable, Sendable {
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

    public init(
      index: Int, title: String, expected: String, outcome: Outcome, failure: Failure? = nil, startedAt: Date? = nil, endedAt: Date? = nil, offsetStart: Double? = nil,
      offsetEnd: Double? = nil, screenshot: String? = nil, audit: [AuditIssue] = [], missingIdentifiers: [String] = []
    ) {
      self.index = index
      self.title = title
      self.expected = expected
      self.outcome = outcome
      self.failure = failure
      self.startedAt = startedAt
      self.endedAt = endedAt
      self.offsetStart = offsetStart
      self.offsetEnd = offsetEnd
      self.screenshot = screenshot
      self.audit = audit
      self.missingIdentifiers = missingIdentifiers
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(index, forKey: .index)
      try container.encode(title, forKey: .title)
      try container.encode(expected, forKey: .expected)
      try container.encode(outcome, forKey: .outcome)
      try container.encode(failure, forKey: .failure)
      try container.encode(startedAt, forKey: .startedAt)
      try container.encode(endedAt, forKey: .endedAt)
      try container.encode(offsetStart, forKey: .offsetStart)
      try container.encode(offsetEnd, forKey: .offsetEnd)
      try container.encode(screenshot, forKey: .screenshot)
      try container.encode(audit, forKey: .audit)
      try container.encode(missingIdentifiers, forKey: .missingIdentifiers)
    }
  }

  public var schemaVersion: Int
  public var app: String
  public var flowID: String
  public var title: String
  public var checklist: [String]
  public var tags: [String]
  public var scenario: String?
  public var device: UITestDevice
  public var testIdentifier: String
  public var runID: String?
  public var startedAt: Date
  public var endedAt: Date
  public var outcome: Outcome
  public var steps: [Step]
  public var rendezvous: [RendezvousMark]
  public var notes: [String]?

  public init(
    app: String, flowID: String, title: String, checklist: [String], tags: [String], scenario: String?, device: UITestDevice, testIdentifier: String, runID: String?,
    startedAt: Date, endedAt: Date, outcome: Outcome, steps: [Step], rendezvous: [RendezvousMark],
    notes: [String]? = nil
  ) {
    self.schemaVersion = Self.currentSchemaVersion
    self.app = app
    self.flowID = flowID
    self.title = title
    self.checklist = checklist
    self.tags = tags
    self.scenario = scenario
    self.device = device
    self.testIdentifier = testIdentifier
    self.runID = runID
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.outcome = outcome
    self.steps = steps
    self.rendezvous = rendezvous
    self.notes = notes
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(schemaVersion, forKey: .schemaVersion)
    try container.encode(app, forKey: .app)
    try container.encode(flowID, forKey: .flowID)
    try container.encode(title, forKey: .title)
    try container.encode(checklist, forKey: .checklist)
    try container.encode(tags, forKey: .tags)
    try container.encode(scenario, forKey: .scenario)
    try container.encode(device, forKey: .device)
    try container.encode(testIdentifier, forKey: .testIdentifier)
    try container.encode(runID, forKey: .runID)
    try container.encode(startedAt, forKey: .startedAt)
    try container.encode(endedAt, forKey: .endedAt)
    try container.encode(outcome, forKey: .outcome)
    try container.encode(steps, forKey: .steps)
    try container.encode(rendezvous, forKey: .rendezvous)
    try container.encodeIfPresent(notes, forKey: .notes)
  }

  /// Sorted keys and whole-second ISO 8601 instants in UTC, which `JSONDecoder`'s `.iso8601` strategy reads back.
  public func jsonData() throws(FlowError) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    do {
      return try encoder.encode(self)
    } catch {
      throw .manifestEncoding(String(describing: error))
    }
  }

  public static func decode(_ data: Data) throws(FlowError) -> FlowManifest {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    do {
      return try decoder.decode(FlowManifest.self, from: data)
    } catch {
      throw .manifestDecoding(String(describing: error))
    }
  }
}
