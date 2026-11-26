import Foundation
import ShadowCore
import XCTest

/// What the runner script tells the test process (it sets each with the `TEST_RUNNER_` prefix, which `xcodebuild` strips).
public struct UITestEnvironment: Sendable, Equatable {
  public static let runVariable = "SHADOW_UITEST_RUN"
  public static let runIDVariable = "SHADOW_UITEST_RUN_ID"
  public static let rendezvousVariable = "SHADOW_UITEST_RENDEZVOUS"
  public static let flowsVariable = "SHADOW_UITEST_FLOWS"

  public let isRunEnabled: Bool
  public let runID: String?
  public let rendezvousDirectory: URL?
  /// Flow ids and tags the runner asked for; empty runs every flow.
  public let selectedFlows: [String]

  public init(variables: [String: String]) {
    isRunEnabled = variables[Self.runVariable] == "1"
    runID = variables[Self.runIDVariable].flatMap { $0.isEmpty ? nil : $0 }
    rendezvousDirectory = variables[Self.rendezvousVariable].flatMap { $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory) }
    selectedFlows = (variables[Self.flowsVariable] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  public static var current: UITestEnvironment { UITestEnvironment(variables: ProcessInfo.processInfo.environment) }

  /// Flows are not regression tests: without the runner they skip, so CI's UI-test job leaves them out.
  public func requireRun() throws {
    guard isRunEnabled else { throw XCTSkip("Set by Scripts/ui-test-run.sh (\(Self.runVariable)=1); flows run only from the UI-test runner") }
    if let runID, !UITestName.isValid(runID) { throw FlowError.invalidRunID(runID) }
  }

  public func selects(flowID: String, tags: [String]) -> Bool {
    selectedFlows.isEmpty || selectedFlows.contains(flowID) || tags.contains { selectedFlows.contains($0) }
  }

  public func requireSelected(flowID: String, tags: [String]) throws {
    guard !selects(flowID: flowID, tags: tags) else { return }
    let miss = tags.isEmpty ? "its id \(flowID) is not among them" : "neither its id \(flowID) nor its tags (\(tags.joined(separator: ", "))) are among them"
    throw XCTSkip("The runner selected only \(selectedFlows.joined(separator: ", ")) (\(Self.flowsVariable)), and \(miss)")
  }
}
