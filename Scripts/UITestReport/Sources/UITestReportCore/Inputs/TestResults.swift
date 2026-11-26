import Foundation

/// `xcrun xcresulttool get test-results tests --path <bundle>`: Test Plan > UI test bundle > Test Suite > Test Case.
public struct TestResultsDocument: Decodable, Sendable {
  public struct Device: Decodable, Sendable {
    public var deviceName: String?
    public var modelName: String?
    public var osVersion: String?
    public var platform: String?
  }

  public struct SourceLocation: Decodable, Sendable {
    public var filePath: String?
    public var lineNumber: Int?
  }

  public struct Node: Decodable, Sendable {
    public var name: String
    public var nodeType: String
    public var nodeIdentifier: String?
    public var result: String?
    public var durationInSeconds: Double?
    public var details: String?
    public var sourceLocation: SourceLocation?
    public var children: [Node]?
  }

  public var devices: [Device]?
  public var testNodes: [Node]

  public static func decode(_ data: Data) throws(ReportError) -> TestResultsDocument {
    do {
      return try JSONDecoder().decode(TestResultsDocument.self, from: data)
    } catch {
      throw .unreadableTestResults(String(describing: error))
    }
  }

  public var testCases: [TestCaseResult] {
    var cases: [TestCaseResult] = []
    func walk(_ node: Node) {
      if node.nodeType == "Test Case" {
        cases.append(TestCaseResult(node))
        return
      }
      node.children?.forEach(walk)
    }
    testNodes.forEach(walk)
    return cases
  }
}

public struct TestCaseResult: Equatable, Sendable {
  public var identifier: String
  public var name: String
  public var outcome: Outcome
  public var durationSeconds: Double?
  public var failures: [FailureReport]
  public var skipMessage: String?

  public init(identifier: String, name: String, outcome: Outcome, durationSeconds: Double?, failures: [FailureReport], skipMessage: String? = nil) {
    self.identifier = identifier
    self.name = name
    self.outcome = outcome
    self.durationSeconds = durationSeconds
    self.failures = failures
    self.skipMessage = skipMessage
  }

  init(_ node: TestResultsDocument.Node) {
    identifier = node.nodeIdentifier ?? node.name
    name = node.name
    outcome = Self.outcome(node.result)
    durationSeconds = node.durationInSeconds
    var failures: [FailureReport] = []
    var skipMessage: String?
    func collect(_ child: TestResultsDocument.Node) {
      if child.nodeType == "Failure Message" { failures.append(Self.failure(child)) }
      if child.nodeType == "Skip Message", skipMessage == nil { skipMessage = child.name }
      child.children?.forEach(collect)
    }
    node.children?.forEach(collect)
    self.failures = failures
    self.skipMessage = skipMessage
  }

  static func outcome(_ result: String?) -> Outcome {
    switch result {
    case "Passed": .passed
    case "Failed": .failed
    case "Skipped": .skipped
    case "Expected Failure": .expectedFailure
    default: .unknown
    }
  }

  /// A failure message reads `File.swift:33: message` when xcresulttool gives no separate location; only the file's name is kept, never a machine path.
  static func failure(_ node: TestResultsDocument.Node) -> FailureReport {
    if let location = node.sourceLocation, let path = location.filePath {
      return FailureReport(message: node.name, file: URL(filePath: path).lastPathComponent, line: location.lineNumber)
    }
    let parts = node.name.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
    if parts.count == 3, let line = Int(parts[1]), parts[0].hasSuffix(".swift") || parts[0].hasSuffix(".m") {
      return FailureReport(message: parts[2].trimmingCharacters(in: .whitespaces), file: URL(filePath: String(parts[0])).lastPathComponent, line: line)
    }
    return FailureReport(message: node.name, file: nil, line: nil)
  }
}

public enum TestIdentifier {
  /// xcresulttool writes `Suite/testName()`, XCTest's own name gives `Suite/testName`; both join as the same test.
  public static func normalized(_ identifier: String) -> String {
    identifier.hasSuffix("()") ? String(identifier.dropLast(2)) : identifier
  }
}
