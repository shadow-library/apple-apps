import ShadowText

enum FindingRepetition {
  static func normalized(_ text: String) -> String {
    text.jsToLowerCase().jsTrim().jsReplace(ProseRegex.whitespaceRunGlobal, " ")
  }

  static func isRepeated(_ findings: [GenerationFinding], previous: [GenerationFinding]) -> Bool {
    guard !previous.isEmpty else { return false }
    let earlier = previous.map { (severity: $0.severity, text: normalized($0.text)) }
    return findings.contains { finding in
      let text = normalized(finding.text)
      return earlier.contains { $0.severity == finding.severity && $0.text.jsEquals(text) }
    }
  }
}
