import Foundation
import ShadowCore

/// Hand-overs between the phone and the Mac in a CloudKit run: each device writes `<kind>.<name>.marker` into the run's shared directory and waits for the other's.
public struct Rendezvous: Sendable {
  public static let defaultTimeout: TimeInterval = 180
  static let pollInterval: TimeInterval = 0.5

  public let directory: URL
  public let device: UITestDevice.Kind

  public init(directory: URL, device: UITestDevice.Kind) {
    self.directory = directory
    self.device = device
  }

  public static func marker(_ name: String, from device: UITestDevice.Kind) -> String { "\(device.rawValue):\(name)" }

  /// Written atomically, so a waiting device never sees half a marker.
  public func signal(_ name: String, at instant: Date = Date()) throws(FlowError) -> FlowManifest.RendezvousMark {
    let file = try url(of: name, from: device)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try Data(instant.formatted(.iso8601).utf8).write(to: file, options: .atomic)
    } catch {
      throw .rendezvousWrite(error.localizedDescription)
    }
    return FlowManifest.RendezvousMark(marker: Self.marker(name, from: device), at: instant)
  }

  /// The mark records when this device saw the marker, so the report can show the hand-over's latency against the signal.
  public func wait(
    for name: String, from other: UITestDevice.Kind, timeout: TimeInterval = defaultTimeout, now: () -> Date = Date.init,
    sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
  ) throws(FlowError) -> FlowManifest.RendezvousMark {
    let file = try url(of: name, from: other)
    let deadline = now().addingTimeInterval(timeout)
    while true {
      let instant = now()
      if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { return FlowManifest.RendezvousMark(marker: Self.marker(name, from: other), at: instant) }
      guard instant < deadline else { throw .markerTimedOut(marker: Self.marker(name, from: other), timeout: timeout) }
      sleep(min(Self.pollInterval, max(0, deadline.timeIntervalSince(instant))))
    }
  }

  private func url(of name: String, from device: UITestDevice.Kind) throws(FlowError) -> URL {
    guard UITestName.isValid(name) else { throw .invalidMarker(name) }
    return directory.appending(path: "\(device.rawValue).\(name).marker", directoryHint: .notDirectory)
  }
}
