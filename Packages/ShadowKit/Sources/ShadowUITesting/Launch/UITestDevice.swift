import Foundation

#if canImport(UIKit)
  import UIKit
#endif

public struct UITestDevice: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable, CaseIterable {
    case phone
    case pad
    case mac
  }

  public let kind: Kind
  public let model: String
  public let os: String

  public init(kind: Kind, model: String, os: String) {
    self.kind = kind
    self.model = model
    self.os = os
  }

  /// An iPad is a touch device on iOS, so it takes the phone's value; a flow that runs there and differs by layout passes `pad:`.
  public func choose<Value>(phone: Value, mac: Value) -> Value {
    choose(phone: phone, pad: phone, mac: mac)
  }

  public func choose<Value>(phone: Value, pad: Value, mac: Value) -> Value {
    switch kind {
    case .phone: phone
    case .pad: pad
    case .mac: mac
    }
  }

  @MainActor
  public static var current: UITestDevice {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    #if os(macOS)
      return UITestDevice(kind: .mac, model: hardwareModel() ?? "Mac", os: osName("macOS", version))
    #elseif canImport(UIKit)
      let device = UIDevice.current
      let model = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? hardwareModel() ?? device.model
      return UITestDevice(kind: device.userInterfaceIdiom == .pad ? .pad : .phone, model: model, os: osName(device.systemName, version))
    #else
      return UITestDevice(kind: .phone, model: hardwareModel() ?? "unknown", os: osName("unknown", version))
    #endif
  }

  static func osName(_ system: String, _ version: OperatingSystemVersion) -> String {
    let numbers = version.patchVersion == 0 ? [version.majorVersion, version.minorVersion] : [version.majorVersion, version.minorVersion, version.patchVersion]
    return "\(system) \(numbers.map(String.init).joined(separator: "."))"
  }

  private static func hardwareModel() -> String? {
    #if os(macOS)
      let name = "hw.model"
    #else
      let name = "hw.machine"
    #endif
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var bytes = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
    let model = String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    return model.isEmpty ? nil : model
  }
}
