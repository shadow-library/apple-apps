import Foundation

/// The accessibility-audit issues an app has accepted, per device and flow, committed as `Apps/<App>/UITests/audit-baseline.json`. An issue is its kind
/// and the element it names (its identifier, else its label), or its description when the audit named no element, so a step reordered or retitled keeps
/// its baseline. A flow the file does not list has accepted nothing.
public struct AuditBaseline: Codable, Equatable, Sendable {
  public static let currentVersion = 1

  public struct Issue: Codable, Hashable, Comparable, Sendable {
    public var kind: String
    public var element: String?
    public var description: String?

    public init(kind: String, element: String?, description: String?) {
      self.kind = kind
      self.element = element
      self.description = description
    }

    public init(_ issue: FlowManifestRecord.AuditIssue) {
      kind = issue.kind
      element = issue.element.flatMap { $0.isEmpty ? nil : $0 }
      description = element == nil ? issue.description : nil
    }

    public static func < (lhs: Issue, rhs: Issue) -> Bool {
      (lhs.kind, lhs.element ?? "", lhs.description ?? "") < (rhs.kind, rhs.element ?? "", rhs.description ?? "")
    }

    public var summary: String { "\(kind): \(element ?? description ?? "")" }
  }

  public struct Finding: Equatable, Sendable {
    public var device: DeviceKind
    public var flow: String
    public var issue: Issue
  }

  public struct Verdict: Equatable, Sendable {
    /// Issues the baseline does not accept: these fail the gate.
    public var new: [Finding]
    /// Accepted issues a flow that ran no longer shows: accept the run again to drop them.
    public var gone: [Finding]
  }

  public var version: Int
  public var app: String
  public var devices: [String: [String: [Issue]]]

  public init(app: String, devices: [String: [String: [Issue]]] = [:]) {
    version = Self.currentVersion
    self.app = app
    self.devices = devices
  }

  public static func decode(_ data: Data) throws(ReportError) -> AuditBaseline {
    let baseline: AuditBaseline
    do {
      baseline = try JSONDecoder().decode(AuditBaseline.self, from: data)
    } catch {
      throw .unreadableAuditBaseline(String(describing: error))
    }
    guard baseline.version == currentVersion else { throw .unreadableAuditBaseline("version \(baseline.version) is not \(currentVersion)") }
    return baseline
  }

  public func jsonData() throws(ReportError) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    do {
      return try encoder.encode(self) + Data("\n".utf8)
    } catch {
      throw .unreadableAuditBaseline(String(describing: error))
    }
  }

  /// The audited flows of a run: those that ran steps with a manifest on a device with results. A skipped flow audited nothing and says nothing.
  static func audited(_ report: RunReport) -> [(device: DeviceKind, flow: String, issues: Set<Issue>)] {
    report.devices.filter(\.status.hasResults).flatMap { device in
      device.flows.filter { $0.hasManifest && $0.outcome != .skipped }.map { flow in
        (device.kind, flow.key, Set(flow.steps.flatMap(\.audit).map(Issue.init)))
      }
    }
  }

  public func verdict(for report: RunReport) -> Verdict {
    var new: [Finding] = []
    var gone: [Finding] = []
    for (device, flow, issues) in Self.audited(report) {
      let accepted = Set(devices[device.rawValue]?[flow] ?? [])
      new += issues.subtracting(accepted).sorted().map { Finding(device: device, flow: flow, issue: $0) }
      gone += accepted.subtracting(issues).sorted().map { Finding(device: device, flow: flow, issue: $0) }
    }
    return Verdict(new: new, gone: gone)
  }

  /// Replaces the entries of every flow the run audited with what it found, keeping the flows it did not run.
  public func accepting(_ report: RunReport) -> AuditBaseline {
    var merged = self
    for (device, flow, issues) in Self.audited(report) { merged.devices[device.rawValue, default: [:]][flow] = issues.sorted() }
    return merged
  }
}
