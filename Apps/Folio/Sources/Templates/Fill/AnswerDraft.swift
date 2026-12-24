import FolioCore

/// The form of a template while it is being filled in. Only what the owner answered is kept, so that defaults go on following the answers they are made from.
nonisolated struct AnswerDraft: Equatable {
  var given: FormAnswers
  /// Whether questions that were left out are pointed at, which starts with the first try to go on.
  var showsMissing = false

  init(_ given: FormAnswers = FormAnswers()) {
    self.given = given
  }

  func text(of field: FormField, _ completed: FormAnswers) -> String { (given[field.key] == nil ? completed : given).text(of: field.key) }
  func date(of field: FormField, _ completed: FormAnswers) -> DateValue? { (given[field.key] == nil ? completed : given).date(of: field.key) }
  func flag(of field: FormField, _ completed: FormAnswers) -> Bool { (given[field.key] == nil ? completed : given).flag(of: field.key) }

  /// What to say under a question; nothing is said about one the owner has not come to yet.
  func problem(with field: FormField, among problems: [FormProblem]) -> FolioError.Code? {
    guard let problem = problems.first(where: { $0.key == field.key }) else { return nil }
    return showsMissing || (given[field.key] != nil && problem.reason != .answerRequired) ? problem.reason : nil
  }
}
