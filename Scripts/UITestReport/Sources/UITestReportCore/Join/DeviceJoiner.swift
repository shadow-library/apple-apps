import Foundation

public struct FileCopy: Equatable, Sendable {
  public var source: String
  public var destination: String

  public init(source: String, destination: String) {
    self.source = source
    self.destination = destination
  }
}

public struct DeviceExport: Sendable {
  public var kind: DeviceKind
  public var tests: [TestCaseResult]
  public var attachments: [AttachmentManifestEntry]
  public var manifests: [String: FlowManifestRecord]
  public var bundleDevice: TestResultsDocument.Device?
  /// Mac recordings are left out: until S1b proves Xcode records only the app's window, one may show the owner's desktop.
  public var withholdsVideo: Bool

  public init(
    kind: DeviceKind, tests: [TestCaseResult], attachments: [AttachmentManifestEntry], manifests: [String: FlowManifestRecord], bundleDevice: TestResultsDocument.Device? = nil,
    withholdsVideo: Bool = false
  ) {
    self.kind = kind
    self.tests = tests
    self.attachments = attachments
    self.manifests = manifests
    self.bundleDevice = bundleDevice
    self.withholdsVideo = withholdsVideo
  }
}

public struct JoinedDevice: Equatable, Sendable {
  public var flows: [FlowReport]
  public var copies: [FileCopy]
  public var model: String?
  public var os: String?
  public var warnings: [String]
  public var withheldVideos: Int
}

public enum DeviceJoiner {
  public static func join(_ export: DeviceExport) -> JoinedDevice {
    var attachmentsByTest: [String: [AttachmentManifestEntry.Attachment]] = [:]
    for entry in export.attachments { attachmentsByTest[TestIdentifier.normalized(entry.testIdentifier), default: []] += entry.attachments }
    var manifestsByTest: [String: FlowManifestRecord] = [:]
    for (identifier, manifest) in export.manifests { manifestsByTest[TestIdentifier.normalized(manifest.testIdentifier.isEmpty ? identifier : manifest.testIdentifier)] = manifest }

    var state = JoinState(device: export.kind, withholdsVideo: export.withholdsVideo)
    var joined = Set<String>()
    for test in export.tests {
      let identifier = TestIdentifier.normalized(test.identifier)
      joined.insert(identifier)
      state.add(test: test, manifest: manifestsByTest[identifier], attachments: attachmentsByTest[identifier] ?? [])
    }
    for (identifier, manifest) in manifestsByTest.sorted(by: { $0.key < $1.key }) where !joined.contains(identifier) {
      state.warnings.append("\(identifier) attached a flow manifest but has no result in the bundle")
      state.add(test: nil, manifest: manifest, attachments: attachmentsByTest[identifier] ?? [])
    }
    let firstManifest = export.tests.lazy.compactMap { manifestsByTest[TestIdentifier.normalized($0.identifier)] }.first ?? manifestsByTest.values.first
    let model = firstManifest?.device.model ?? export.bundleDevice?.modelName ?? export.bundleDevice?.deviceName
    let os = firstManifest?.device.os ?? export.bundleDevice.flatMap(Self.osName)
    return JoinedDevice(flows: state.flows, copies: state.copies, model: model, os: os, warnings: state.warnings, withheldVideos: state.withheldVideos)
  }

  static func osName(_ device: TestResultsDocument.Device) -> String? {
    guard let version = device.osVersion else { return nil }
    guard let platform = device.platform?.replacingOccurrences(of: " Simulator", with: "") else { return version }
    return "\(platform) \(version)"
  }

  /// A manifest's screenshot name as a path under `shots/<device>/`, with only `A-Za-z0-9._-` in each segment and no `.` or `..` segment.
  public static func screenshotPath(_ name: String, device: DeviceKind) -> String {
    let segments = name.split(separator: "/").map(safeSegment).filter { $0 != "." && $0 != ".." && !$0.isEmpty }
    return (["shots", device.rawValue] + segments).joined(separator: "/")
  }

  static func safeSegment(_ segment: Substring) -> String {
    String(segment.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") ? $0 : "-" })
  }
}

private struct JoinState {
  let device: DeviceKind
  let withholdsVideo: Bool
  var flows: [FlowReport] = []
  var copies: [FileCopy] = []
  var warnings: [String] = []
  var withheldVideos = 0
  private var usedKeys = Set<String>()
  private var usedPaths = Set<String>()

  init(device: DeviceKind, withholdsVideo: Bool) {
    self.device = device
    self.withholdsVideo = withholdsVideo
  }

  mutating func add(test: TestCaseResult?, manifest: FlowManifestRecord?, attachments: [AttachmentManifestEntry.Attachment]) {
    let identifier = test?.identifier ?? manifest?.testIdentifier ?? "unknown"
    let key = uniqueKey(manifest?.flowID ?? "test:\(TestIdentifier.normalized(identifier))")
    if let manifest, manifest.device.kind != device {
      warnings.append("\(manifest.flowID) reports a \(manifest.device.kind.rawValue) device in the \(device.rawValue) bundle")
    }
    let videos = videoReports(attachments, key: key)
    let steps = (manifest?.steps ?? []).map { step(from: $0, manifest: manifest, attachments: attachments, videos: videos, key: key) }
    flows.append(
      FlowReport(
        key: key, flowID: manifest?.flowID, title: manifest?.title ?? test?.name ?? identifier, testIdentifier: identifier, outcome: test?.outcome ?? manifest?.outcome ?? .unknown,
        durationSeconds: test?.durationSeconds ?? duration(manifest), tags: manifest?.tags ?? [], checklist: manifest?.checklist ?? [], scenario: manifest?.scenario,
        failures: manifest == nil ? test?.failures ?? [] : outsideStepFailures(test, manifest: manifest), skipMessage: test?.skipMessage, notes: manifest?.notes ?? [],
        steps: steps, videos: videos))
  }

  private func duration(_ manifest: FlowManifestRecord?) -> Double? {
    guard let start = manifest?.startedAt, let end = manifest?.endedAt else { return nil }
    return end.timeIntervalSince(start)
  }

  /// With a manifest, xcresult failures already appear on their steps; a failed test whose steps all passed keeps its messages at the flow.
  private func outsideStepFailures(_ test: TestCaseResult?, manifest: FlowManifestRecord?) -> [FailureReport] {
    guard let test, test.outcome == .failed, let manifest, !manifest.steps.contains(where: { $0.failure != nil }) else { return [] }
    return test.failures
  }

  private mutating func uniqueKey(_ base: String) -> String {
    var key = base
    var counter = 2
    while usedKeys.contains(key) {
      key = "\(base)~\(counter)"
      counter += 1
    }
    usedKeys.insert(key)
    return key
  }

  private mutating func videoReports(_ attachments: [AttachmentManifestEntry.Attachment], key: String) -> [VideoReport] {
    let videos = attachments.filter { $0.kind == .video }.sorted { ($0.timestamp ?? 0) < ($1.timestamp ?? 0) }
    guard !withholdsVideo else {
      withheldVideos += videos.count
      return []
    }
    let stem = DeviceJoiner.safeSegment(Substring(key))
    return videos.enumerated().map { index, video in
      let path = "video/\(device.rawValue)/\(stem)\(index == 0 ? "" : "-\(index + 1)").mp4"
      copies.append(FileCopy(source: video.exportedFileName, destination: path))
      return VideoReport(path: path, startedAt: video.instant)
    }
  }

  private mutating func step(
    from step: FlowManifestRecord.Step, manifest: FlowManifestRecord?, attachments: [AttachmentManifestEntry.Attachment], videos: [VideoReport], key: String
  ) -> StepReport {
    var screenshot: String?
    if let name = step.screenshot {
      if let attachment = attachments.first(where: { $0.isScreenshot(named: name) }) {
        let path = DeviceJoiner.screenshotPath(name, device: device)
        if usedPaths.insert(path).inserted {
          copies.append(FileCopy(source: attachment.exportedFileName, destination: path))
          screenshot = path
        } else {
          warnings.append("\(key) step \(step.index): screenshot \(name) was already taken by another step")
        }
      } else {
        warnings.append("\(key) step \(step.index): screenshot \(name) is not among the exported attachments")
      }
    }
    return StepReport(
      index: step.index, title: step.title, expected: step.expected, outcome: step.outcome,
      failure: step.failure.map { FailureReport(message: $0.message, file: $0.file.map { URL(filePath: $0).lastPathComponent }, line: $0.line) }, audit: step.audit,
      missingIdentifiers: step.missingIdentifiers, screenshot: screenshot,
      seek: VideoSeekCalculator.seek(stepStart: step.startedAt, stepOffset: step.offsetStart, flowStart: manifest?.startedAt, videos: videos.map(\.startedAt)))
  }
}
