import AccrueCore
import Foundation
import ShadowAppShell

nonisolated enum SettingsCopy {
  static func zone(_ identifier: String) -> String {
    identifier.replacingOccurrences(of: "_", with: " ")
  }

  /// "UTC+05:30" at the instant, or nil for a zone this device does not know.
  static func offset(of identifier: String, at date: Date) -> String? {
    TimeZone(identifier: identifier).map { offset(of: $0, at: date) }
  }

  static func offset(of zone: TimeZone, at date: Date) -> String {
    let minutes = zone.secondsFromGMT(for: date) / 60
    let magnitude = abs(minutes)
    return String(format: "UTC%@%02d:%02d", minutes < 0 ? "-" : "+", magnitude / 60, magnitude % 60)
  }

  static func version(bundle: Bundle = .main) -> String {
    AppVersion(bundle: bundle).text
  }
}
