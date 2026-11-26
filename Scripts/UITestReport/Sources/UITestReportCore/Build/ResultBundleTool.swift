import Foundation
import Synchronization

public protocol ResultBundleTool: Sendable {
  func testResults(bundle: URL) throws(ReportError) -> Data
  func exportAttachments(bundle: URL, to directory: URL) throws(ReportError)
}

public struct XcrunResultBundleTool: ResultBundleTool {
  public init() {}

  public func testResults(bundle: URL) throws(ReportError) -> Data {
    try run(["xcresulttool", "get", "test-results", "tests", "--path", bundle.path(percentEncoded: false)])
  }

  public func exportAttachments(bundle: URL, to directory: URL) throws(ReportError) {
    _ = try run(["xcresulttool", "export", "attachments", "--path", bundle.path(percentEncoded: false), "--output-path", directory.path(percentEncoded: false)])
  }

  private func run(_ arguments: [String]) throws(ReportError) -> Data {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/xcrun")
    process.arguments = arguments
    let output = Pipe()
    let errors = Pipe()
    process.standardOutput = output
    process.standardError = errors
    do {
      try process.run()
    } catch {
      throw .toolFailed(tool: "xcrun \(arguments[0])", status: -1, output: error.localizedDescription)
    }
    let errorData = ErrorBuffer()
    errors.fileHandleForReading.readabilityHandler = { handle in errorData.append(handle.availableData) }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    errors.fileHandleForReading.readabilityHandler = nil
    guard process.terminationStatus == 0 else {
      throw .toolFailed(tool: "xcrun \(arguments.prefix(3).joined(separator: " "))", status: process.terminationStatus, output: String(decoding: errorData.data, as: UTF8.self))
    }
    return data
  }
}

private final class ErrorBuffer: Sendable {
  private let buffer = Mutex(Data())

  func append(_ data: Data) { buffer.withLock { $0.append(data) } }

  var data: Data { buffer.withLock { $0 } }
}
