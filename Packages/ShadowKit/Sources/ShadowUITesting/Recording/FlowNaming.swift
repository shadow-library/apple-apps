import Foundation

enum FlowNaming {
  static let maximumSlugLength = 60

  /// `<flow-id>/<nn>-<step-slug>.png`, unique within a run per device because flow ids are and the index is.
  static func screenshotName(flowID: String, index: Int, title: String) -> String {
    "\(flowID)/\(String(format: "%02d", index))-\(slug(title)).png"
  }

  static func activityName(index: Int, title: String) -> String { "\(String(format: "%02d", index)) \(title)" }

  static func slug(_ title: String) -> String {
    let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    var slug = ""
    for scalar in folded.unicodeScalars {
      if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
        slug.unicodeScalars.append(scalar)
      } else if !slug.isEmpty, slug.last != "-" {
        slug.append("-")
      }
    }
    let trimmed = String(slug.prefix(maximumSlugLength)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? "step" : trimmed
  }

  /// XCTest names a test `-[Class method]`, sometimes with the module before the class; result bundles name it `Class/method()`, which the report joins on.
  static func testIdentifier(fromTestName name: String) -> String {
    let inner = name.hasPrefix("-[") && name.hasSuffix("]") ? String(name.dropFirst(2).dropLast()) : name
    let parts = inner.split(separator: " ", maxSplits: 1)
    guard parts.count == 2 else { return inner }
    let className = parts[0].split(separator: ".").last.map(String.init) ?? String(parts[0])
    let method = parts[1].hasSuffix(")") ? String(parts[1]) : "\(parts[1])()"
    return "\(className)/\(method)"
  }

  /// Dot-separated segments of `a-z`, `0-9` and `-`, such as `memoir.onboarding.money-only`, since the id names screenshot folders.
  static func isValidFlowID(_ id: String) -> Bool {
    let segments = id.split(separator: ".", omittingEmptySubsequences: false)
    return !segments.isEmpty
      && segments.allSatisfy { segment in
        !segment.isEmpty && segment.first != "-" && segment.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
      }
  }
}
