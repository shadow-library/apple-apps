import Foundation
import Testing

@testable import UITestReportCore

enum TestTimeLimit {
  static let quick = TimeLimitTrait.timeLimit(.minutes(5))
  static let standard = TimeLimitTrait.timeLimit(.minutes(10))
}

enum Fixture {
  static func data(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  static func flowManifest() throws -> FlowManifestRecord { try FlowManifestRecord.decode(data("flow-manifest.json")) }
}

final class TemporaryDirectory {
  let url: URL

  init() throws {
    url = FileManager.default.temporaryDirectory.appending(path: "uitest-report-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  func write(_ data: Data, to path: String) throws {
    let destination = url.appending(path: path)
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: destination)
  }

  func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: path).path(percentEncoded: false)) }
}

enum Pixels {
  static func image(width: Int, height: Int, fill: (UInt8, UInt8, UInt8), block: (size: Int, colour: (UInt8, UInt8, UInt8))? = nil) -> RGBAImage {
    var pixels: [UInt8] = []
    pixels.reserveCapacity(width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        let colour = block.map { x < $0.size && y < $0.size ? $0.colour : fill } ?? fill
        pixels += [colour.0, colour.1, colour.2, 255]
      }
    }
    return RGBAImage(width: width, height: height, pixels: pixels)
  }

  static func png(_ image: RGBAImage, in directory: TemporaryDirectory, at path: String) throws -> URL {
    let url = directory.url.appending(path: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    #expect(image.writePNG(to: url))
    return url
  }
}

struct ScriptedScreenshots: ScreenshotComparing {
  var results: [String: ScreenshotComparison]

  func compare(current: URL, baseline: URL, diffOutput: URL) -> ScreenshotComparison {
    results[current.lastPathComponent] ?? .matching
  }
}

enum Sample {
  static func step(_ index: Int, _ title: String, outcome: Outcome = .passed, screenshot: String? = nil, audit: [FlowManifestRecord.AuditIssue] = []) -> StepReport {
    StepReport(index: index, title: title, expected: "\(title) works.", outcome: outcome, audit: audit, screenshot: screenshot)
  }

  static func flow(_ key: String, outcome: Outcome = .passed, steps: [StepReport] = [], videos: [VideoReport] = []) -> FlowReport {
    FlowReport(key: key, flowID: key, title: "Flow \(key)", testIdentifier: "Flows/test\(key)", outcome: outcome, steps: steps, videos: videos)
  }

  static func device(_ kind: DeviceKind, status: DeviceStatus = .completed, flows: [FlowReport]) -> DeviceReport {
    DeviceReport(kind: kind, status: status, exitCode: 0, log: nil, model: kind == .phone ? "iPhone 17" : "Mac", os: nil, flows: flows)
  }

  static func report(
    runID: String = "20261126-101500-f042187", devices: [DeviceReport], flowsFilter: [String] = [], comparison: Comparison = .none(reason: "no accepted run")
  ) -> RunReport {
    RunReport(
      app: "Memoir", runID: runID, git: RunReport.Git(sha: "f042187aaaaaaaaa", dirty: false), xcodeVersion: "Xcode 27.2", macOSVersion: "27.2.1", startedAt: nil,
      endedAt: nil, sync: "inert", flowsFilter: flowsFilter, setupFailure: nil, devices: devices, comparison: comparison)
  }
}
