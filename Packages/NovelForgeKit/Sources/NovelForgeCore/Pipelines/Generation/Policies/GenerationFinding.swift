typealias GenerationFinding = CheckFinding

enum GenerationVerdict: String, CaseIterable, Sendable {
  case consistent
  case contradiction
  case evaluationFailed = "evaluation_failed"
}

struct JudgeCompliance: Equatable, Sendable {
  let compliant: Bool
  let issues: [String]
}
