import Foundation

enum HTML {
  static func escape(_ text: String) -> String {
    var escaped = ""
    escaped.reserveCapacity(text.count)
    for character in text {
      switch character {
      case "&": escaped += "&amp;"
      case "<": escaped += "&lt;"
      case ">": escaped += "&gt;"
      case "\"": escaped += "&quot;"
      case "'": escaped += "&#39;"
      default: escaped.append(character)
      }
    }
    return escaped
  }

  static func href(_ path: String, fragment: String? = nil) -> String {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "?#;")
    let encoded = path.split(separator: "/", omittingEmptySubsequences: false).map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }.joined(separator: "/")
    return escape(fragment.map { "\(encoded)#\($0)" } ?? encoded)
  }

  /// Lowercase `a-z0-9-` only, so an id or class built from a flow key or test name is always valid and never collides with markup.
  static func token(_ text: String) -> String {
    var token = ""
    for scalar in text.lowercased().unicodeScalars {
      if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
        token.unicodeScalars.append(scalar)
      } else if !token.isEmpty, token.last != "-" {
        token.append("-")
      }
    }
    let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? "x" : trimmed
  }

  static func duration(_ seconds: Double) -> String {
    let whole = Int(seconds.rounded())
    guard whole >= 60 else { return String(format: "%.1f s", seconds) }
    let minutes = whole / 60
    guard minutes >= 60 else { return "\(minutes) min \(whole % 60) s" }
    return "\(minutes / 60) h \(minutes % 60) min"
  }

  static func clock(_ seconds: Double) -> String {
    let whole = Int(seconds)
    return String(format: "%d:%02d", whole / 60, whole % 60)
  }

  static func instant(_ date: Date) -> String {
    date.formatted(.iso8601.year().month().day().dateSeparator(.dash).dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeSeparator(.colon)) + " UTC"
  }
}
