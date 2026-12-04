import Foundation

public enum ReportError: Error, Equatable, Sendable, CustomStringConvertible {
  case unreadableFlowManifest(String)
  case unsupportedFlowManifestVersion(Int)
  case unreadableTestResults(String)
  case unreadableAttachmentManifest(String)
  case unreadableRunInfo(String)
  case unreadableRunReport(String)
  case unsupportedRunReportVersion(Int)
  case invalidRunID(String)
  case toolFailed(tool: String, status: Int32, output: String)
  case fileSystem(String)
  case invalidArguments(String)
  case unreadableAuditBaseline(String)

  public var code: String {
    switch self {
    case .unreadableFlowManifest: "uitest-report.flow-manifest.unreadable"
    case .unsupportedFlowManifestVersion: "uitest-report.flow-manifest.unsupported-version"
    case .unreadableTestResults: "uitest-report.test-results.unreadable"
    case .unreadableAttachmentManifest: "uitest-report.attachments.unreadable"
    case .unreadableRunInfo: "uitest-report.run-info.unreadable"
    case .unreadableRunReport: "uitest-report.run-report.unreadable"
    case .unsupportedRunReportVersion: "uitest-report.run-report.unsupported-version"
    case .invalidRunID: "uitest-report.run-id.invalid"
    case .toolFailed: "uitest-report.tool.failed"
    case .fileSystem: "uitest-report.file-system"
    case .invalidArguments: "uitest-report.arguments.invalid"
    case .unreadableAuditBaseline: "uitest-report.audit-baseline.unreadable"
    }
  }

  public var description: String {
    switch self {
    case .unreadableFlowManifest(let detail): "\(code): \(detail)"
    case .unsupportedFlowManifestVersion(let version): "\(code): schema version \(version)"
    case .unreadableTestResults(let detail): "\(code): \(detail)"
    case .unreadableAttachmentManifest(let detail): "\(code): \(detail)"
    case .unreadableRunInfo(let detail): "\(code): \(detail)"
    case .unreadableRunReport(let detail): "\(code): \(detail)"
    case .unsupportedRunReportVersion(let version): "\(code): schema version \(version)"
    case .invalidRunID(let id): "\(code): '\(id)'"
    case .toolFailed(let tool, let status, let output): "\(code): \(tool) exited \(status): \(output)"
    case .fileSystem(let detail): "\(code): \(detail)"
    case .invalidArguments(let detail): "\(code): \(detail)"
    case .unreadableAuditBaseline(let detail): "\(code): \(detail)"
    }
  }
}
