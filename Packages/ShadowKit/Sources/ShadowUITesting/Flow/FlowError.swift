import Foundation
import ShadowCore

public enum FlowError: ShadowError, Equatable {
  case invalidFlow(String)
  case invalidRunID(String)
  case launchOptions(UITestLaunchError)
  case elementMissing(identifier: String, timeout: TimeInterval, onScreen: [String])
  case elementNotHittable(identifier: String, timeout: TimeInterval)
  case elementStillPresent(identifier: String, timeout: TimeInterval)
  case elementsUnreadable(String)
  case rendezvousUnavailable
  case invalidMarker(String)
  case rendezvousWrite(String)
  case markerTimedOut(marker: String, timeout: TimeInterval)
  case manifestEncoding(String)
  case manifestDecoding(String)

  public var code: String {
    switch self {
    case .invalidFlow: "uitest-flow.invalid-flow"
    case .invalidRunID: "uitest-flow.invalid-run-id"
    case .launchOptions(let error): error.code
    case .elementMissing: "uitest-flow.element-missing"
    case .elementNotHittable: "uitest-flow.element-not-hittable"
    case .elementStillPresent: "uitest-flow.element-still-present"
    case .elementsUnreadable: "uitest-flow.elements-unreadable"
    case .rendezvousUnavailable: "uitest-flow.rendezvous-unavailable"
    case .invalidMarker: "uitest-flow.invalid-marker"
    case .rendezvousWrite: "uitest-flow.rendezvous-write"
    case .markerTimedOut: "uitest-flow.marker-timed-out"
    case .manifestEncoding: "uitest-flow.manifest-encoding"
    case .manifestDecoding: "uitest-flow.manifest-decoding"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .invalidFlow(let reason): "The flow is not valid: \(reason)."
    case .invalidRunID(let runID): "The run id “\(runID)” in \(UITestEnvironment.runIDVariable) is not 1 to 40 of a-z, 0-9 and -."
    case .launchOptions(let error): error.errorDescription
    case .elementMissing(let identifier, let timeout, let onScreen):
      "“\(identifier)” did not appear within \(Self.seconds(timeout)). " + (onScreen.isEmpty ? "No identifiers are on screen." : "On screen: \(onScreen.joined(separator: ", ")).")
    case .elementNotHittable(let identifier, let timeout): "“\(identifier)” exists but could not be tapped within \(Self.seconds(timeout)): it is hidden, covered or off screen."
    case .elementStillPresent(let identifier, let timeout): "“\(identifier)” was still on screen after \(Self.seconds(timeout))."
    case .elementsUnreadable(let reason): "The app's elements could not be read (\(reason))."
    case .rendezvousUnavailable: "This run has no rendezvous directory (\(UITestEnvironment.rendezvousVariable)); only CloudKit runs hand over between devices."
    case .invalidMarker(let name): "The marker “\(name)” is not 1 to 40 of a-z, 0-9 and -."
    case .rendezvousWrite(let reason): "The rendezvous marker could not be written (\(reason))."
    case .markerTimedOut(let marker, let timeout): "Sync too slow: “\(marker)” did not arrive within \(Self.seconds(timeout))."
    case .manifestEncoding(let reason): "The flow manifest could not be encoded (\(reason))."
    case .manifestDecoding(let reason): "The flow manifest could not be decoded (\(reason))."
    }
  }

  private static func seconds(_ interval: TimeInterval) -> String { String(format: "%g s", interval) }
}

/// A helper's failure with the flow line that called it, so the report points at the step's code rather than the library's.
public struct FlowStepError: Error, CustomStringConvertible {
  public let error: FlowError
  public let file: String
  public let line: Int

  public init(_ error: FlowError, file: StaticString, line: UInt) {
    self.error = error
    self.file = "\(file)"
    self.line = Int(line)
  }

  public var description: String { error.errorDescription ?? error.code }
}
