import Foundation

/// Rebuilding replaces everything an earlier build wrote in the run directory (contract K4) and leaves the result bundles alone.
public struct ReportBuilder: Sendable {
  public static let generatedFolders = ["shots", "video", "baseline", "diff"]
  static let exportFolder = ".attachments"

  public let runDirectory: URL
  public let tool: any ResultBundleTool
  public let screenshots: any ScreenshotComparing
  public let against: String?
  /// Makes this run the app's accepted run when it has none yet and `RunReport.canBecomeFirstBaseline` holds.
  public let acceptsFirstRun: Bool

  public init(
    runDirectory: URL, tool: any ResultBundleTool, screenshots: any ScreenshotComparing = PixelScreenshotComparer(), against: String? = nil, acceptsFirstRun: Bool = false
  ) {
    self.runDirectory = runDirectory
    self.tool = tool
    self.screenshots = screenshots
    self.against = against
    self.acceptsFirstRun = acceptsFirstRun
  }

  public var appDirectory: URL { runDirectory.deletingLastPathComponent() }

  @discardableResult
  public func build() throws(ReportError) -> RunReport {
    let info = try readInfo()
    let fileManager = FileManager.default
    for folder in Self.generatedFolders + [Self.exportFolder] { try? fileManager.removeItem(at: runDirectory.appending(path: folder)) }
    var devices: [DeviceReport] = []
    for kind in info.devices.sorted() { devices.append(device(kind, info: info)) }
    try? fileManager.removeItem(at: runDirectory.appending(path: Self.exportFolder))
    var report = RunReport(
      app: info.app, runID: info.runID, git: RunReport.Git(sha: info.gitSHA, dirty: info.isDirty), xcodeVersion: info.xcodeVersion, macOSVersion: info.macOSVersion,
      startedAt: info.startedAt, endedAt: info.endedAt, sync: info.sync, flowsFilter: info.flowsFilter, setupFailure: info.setupFailure, interrupted: info.interrupted,
      devices: devices, comparison: .none(reason: "no accepted run"))
    if acceptsFirstRun, against == nil, acceptedRunID == nil, report.canBecomeFirstBaseline { try accept(report.runID) }
    report.comparison = comparison(for: report)
    try write(report.jsonData(), to: RunReport.fileName)
    try write(Data(ReportRenderer(report: report).render().utf8), to: "index.html")
    return report
  }

  public var indexURL: URL { runDirectory.appending(path: "index.html") }

  private func readInfo() throws(ReportError) -> RunInfo {
    let url = runDirectory.appending(path: RunInfo.fileName)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw .unreadableRunInfo("no \(RunInfo.fileName) in \(runDirectory.lastPathComponent)") }
    let info = try RunInfo.parse(text)
    guard info.runID == runDirectory.lastPathComponent else { throw .unreadableRunInfo("run id \(info.runID) does not match its folder \(runDirectory.lastPathComponent)") }
    return info
  }

  private func write(_ data: Data, to name: String) throws(ReportError) {
    do {
      try data.write(to: runDirectory.appending(path: name), options: .atomic)
    } catch {
      throw .fileSystem("could not write \(name): \(error.localizedDescription)")
    }
  }

  private func device(_ kind: DeviceKind, info: RunInfo) -> DeviceReport {
    let logPath = "logs/\(kind.rawValue)-xcodebuild.log"
    let log = FileManager.default.fileExists(atPath: runDirectory.appending(path: logPath).path(percentEncoded: false)) ? logPath : nil
    let state = info.deviceStates[kind] ?? .notStarted(reason: nil)
    var exitCode: Int32?
    if case .finished(let code) = state { exitCode = code }
    if case .notStarted(let reason) = state {
      return DeviceReport(kind: kind, status: .notStarted(reason: reason ?? info.setupFailure), exitCode: nil, log: log, model: nil, os: nil, flows: [])
    }
    let bundle = runDirectory.appending(path: "result-\(kind.rawValue).xcresult", directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: bundle.appending(path: "Info.plist").path(percentEncoded: false)) else {
      return DeviceReport(kind: kind, status: status(state, fallback: .noResults(reason: "no result bundle")), exitCode: exitCode, log: log, model: nil, os: nil, flows: [])
    }
    do throws(ReportError) {
      let joined = try join(kind, bundle: bundle)
      let status = joined.flows.isEmpty ? DeviceStatus.noResults(reason: "no test ran; the build may have failed, see the log") : .completed
      var warnings = joined.warnings
      warnings += place(joined.copies)
      return DeviceReport(
        kind: kind, status: self.status(state, fallback: status), exitCode: exitCode, log: log, model: joined.model, os: joined.os, videoWithheld: joined.withheldVideos > 0,
        warnings: warnings, flows: joined.flows)
    } catch {
      return DeviceReport(
        kind: kind, status: status(state, fallback: .noResults(reason: "the result bundle could not be read")), exitCode: exitCode, log: log, model: nil, os: nil,
        warnings: [error.description], flows: [])
    }
  }

  private func status(_ state: RunInfo.DeviceState, fallback: DeviceStatus) -> DeviceStatus {
    switch state {
    case .timedOut: .timedOut
    case .interrupted, .running: .interrupted
    case .finished, .notStarted: fallback
    }
  }

  private func join(_ kind: DeviceKind, bundle: URL) throws(ReportError) -> JoinedDevice {
    let results = try TestResultsDocument.decode(tool.testResults(bundle: bundle))
    let exportDirectory = runDirectory.appending(path: Self.exportFolder).appending(path: kind.rawValue, directoryHint: .isDirectory)
    do {
      try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
    } catch {
      throw .fileSystem("could not create \(exportDirectory.lastPathComponent): \(error.localizedDescription)")
    }
    try tool.exportAttachments(bundle: bundle, to: exportDirectory)
    let manifestURL = exportDirectory.appending(path: "manifest.json")
    let entries: [AttachmentManifestEntry]
    if let data = try? Data(contentsOf: manifestURL) { entries = try AttachmentManifestEntry.decode(data) } else { entries = [] }
    var manifests: [String: FlowManifestRecord] = [:]
    var warnings: [String] = []
    for entry in entries {
      for attachment in entry.attachments where attachment.kind == .flowManifest {
        guard let data = try? Data(contentsOf: exportDirectory.appending(path: attachment.exportedFileName)) else { continue }
        do throws(ReportError) {
          manifests[entry.testIdentifier] = try FlowManifestRecord.decode(data)
        } catch {
          warnings.append("\(entry.testIdentifier): \(error.description)")
        }
      }
    }
    var joined = DeviceJoiner.join(
      DeviceExport(
        kind: kind, tests: results.testCases, attachments: entries, manifests: manifests, bundleDevice: results.devices?.first, withholdsVideo: kind == .mac))
    joined.warnings = warnings + joined.warnings
    joined.copies = joined.copies.map { FileCopy(source: exportDirectory.appending(path: $0.source).path(percentEncoded: false), destination: $0.destination) }
    return joined
  }

  private func place(_ copies: [FileCopy]) -> [String] {
    let fileManager = FileManager.default
    var warnings: [String] = []
    for copy in copies {
      let destination = runDirectory.appending(path: copy.destination)
      do {
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: destination)
        try fileManager.moveItem(at: URL(filePath: copy.source), to: destination)
      } catch {
        warnings.append("could not place \(copy.destination): \(error.localizedDescription)")
      }
    }
    return warnings
  }

  private var acceptedLink: String { appDirectory.appending(path: "accepted").path(percentEncoded: false) }

  public var acceptedRunID: String? { (try? FileManager.default.destinationOfSymbolicLink(atPath: acceptedLink)).map { URL(filePath: $0).lastPathComponent } }

  private func accept(_ runID: String) throws(ReportError) {
    do {
      try FileManager.default.createSymbolicLink(atPath: acceptedLink, withDestinationPath: runID)
    } catch {
      throw .fileSystem("could not make \(runID) the accepted run: \(error.localizedDescription)")
    }
  }

  private func comparison(for report: RunReport) -> Comparison {
    guard let baselineID = against ?? acceptedRunID else { return .none(reason: "no accepted run") }
    guard baselineID != report.runID else { return .isBaseline }
    guard RunID.isValid(baselineID) else { return .none(reason: "'\(baselineID)' is not a run id") }
    let baselineDirectory = appDirectory.appending(path: baselineID, directoryHint: .isDirectory)
    guard let data = try? Data(contentsOf: baselineDirectory.appending(path: RunReport.fileName)) else { return .none(reason: "run \(baselineID) has no \(RunReport.fileName)") }
    let baseline: RunReport
    do throws(ReportError) {
      baseline = try RunReport.decode(data)
    } catch {
      do throws(ReportError) {
        baseline = try ReportBuilder(runDirectory: baselineDirectory, tool: tool, screenshots: screenshots).build()
      } catch let rebuild {
        return .none(reason: "run \(baselineID): \(error.description); rebuilding it failed: \(rebuild.description)")
      }
    }
    let comparer = RunComparer(currentDirectory: runDirectory, baselineDirectory: baselineDirectory, screenshots: screenshots)
    return .against(comparer.compare(current: report, baseline: baseline))
  }
}
