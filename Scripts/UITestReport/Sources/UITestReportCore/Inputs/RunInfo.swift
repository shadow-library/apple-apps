import Foundation

/// What `Scripts/ui-test-run.sh` records in `run-info.txt` as the run goes: `key=value` lines, a later line overriding an earlier one.
public struct RunInfo: Equatable, Sendable {
  public static let fileName = "run-info.txt"

  public enum DeviceState: Equatable, Sendable {
    case notStarted(reason: String?)
    case running
    case finished(exitCode: Int32)
    case timedOut
    case interrupted
  }

  public var app: String
  public var runID: String
  public var gitSHA: String?
  public var isDirty: Bool
  public var xcodeVersion: String?
  public var macOSVersion: String?
  public var startedAt: Date?
  public var endedAt: Date?
  public var sync: String
  public var flowsFilter: [String]
  /// The run's appearance and simulator text size when it asked for them; nil is the default light, large run.
  public var appearance: String?
  public var contentSize: String?
  public var devices: [DeviceKind]
  public var deviceStates: [DeviceKind: DeviceState]
  public var setupFailure: String?
  public var interrupted: Bool

  public init(
    app: String, runID: String, gitSHA: String? = nil, isDirty: Bool = false, xcodeVersion: String? = nil, macOSVersion: String? = nil, startedAt: Date? = nil,
    endedAt: Date? = nil, sync: String = "inert", flowsFilter: [String] = [], appearance: String? = nil, contentSize: String? = nil, devices: [DeviceKind],
    deviceStates: [DeviceKind: DeviceState] = [:], setupFailure: String? = nil,
    interrupted: Bool = false
  ) {
    self.app = app
    self.runID = runID
    self.gitSHA = gitSHA
    self.isDirty = isDirty
    self.xcodeVersion = xcodeVersion
    self.macOSVersion = macOSVersion
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.sync = sync
    self.flowsFilter = flowsFilter
    self.appearance = appearance
    self.contentSize = contentSize
    self.devices = devices
    self.deviceStates = deviceStates
    self.setupFailure = setupFailure
    self.interrupted = interrupted
  }

  public static func parse(_ text: String) throws(ReportError) -> RunInfo {
    var values: [String: String] = [:]
    for line in text.split(whereSeparator: \.isNewline) {
      guard let separator = line.firstIndex(of: "=") else { continue }
      values[String(line[..<separator])] = String(line[line.index(after: separator)...])
    }
    guard let app = values["app"], !app.isEmpty else { throw .unreadableRunInfo("no app") }
    guard let runID = values["runID"], RunID.isValid(runID) else { throw .unreadableRunInfo("no valid runID") }
    let devices = list(values["devices"]).compactMap(DeviceKind.init(rawValue:))
    var states: [DeviceKind: DeviceState] = [:]
    for device in devices {
      states[device] = state(values["\(device.rawValue).state"], exitCode: values["\(device.rawValue).exit"], reason: values["\(device.rawValue).reason"])
    }
    return RunInfo(
      app: app, runID: runID, gitSHA: values["sha"].flatMap { $0.isEmpty ? nil : $0 }, isDirty: values["dirty"] == "true", xcodeVersion: values["xcode"],
      macOSVersion: values["macos"], startedAt: instant(values["startedAt"]), endedAt: instant(values["endedAt"]), sync: values["sync"] ?? "inert",
      flowsFilter: list(values["flows"]), appearance: nonEmpty(values["appearance"]), contentSize: nonEmpty(values["contentSize"]), devices: devices, deviceStates: states,
      setupFailure: values["setupFailure"].flatMap { $0.isEmpty ? nil : $0 },
      interrupted: values["interrupted"] == "true")
  }

  private static func nonEmpty(_ value: String?) -> String? { value.flatMap { $0.isEmpty ? nil : $0 } }

  private static func list(_ value: String?) -> [String] {
    (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  private static func instant(_ value: String?) -> Date? {
    guard let value else { return nil }
    return try? Date(value, strategy: .iso8601)
  }

  private static func state(_ value: String?, exitCode: String?, reason: String?) -> DeviceState {
    switch value {
    case "running": .running
    case "finished": .finished(exitCode: exitCode.flatMap { Int32($0) } ?? 1)
    case "timed-out": .timedOut
    case "interrupted": .interrupted
    default: .notStarted(reason: reason)
    }
  }
}

public enum RunID {
  /// `YYYYMMDD-HHMMSS-<sha7>`, the only names the runner creates, prunes or points at.
  public static func isValid(_ id: String) -> Bool {
    let parts = id.split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0].count == 8, parts[1].count == 6, parts[2].count == 7 else { return false }
    return parts[0].allSatisfy(\.isASCIIDigit) && parts[1].allSatisfy(\.isASCIIDigit) && parts[2].allSatisfy { $0.isASCIIDigit || ("a"..."f").contains($0) }
  }
}

extension Character {
  var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
