import ShadowCore

extension FolioError.Code {
  /// The template is here, but its page is gone or has not arrived from the other device yet.
  public static let templateContentAbsent: Self = "folio.templates.content_absent"
  /// A newer version of the app made the template.
  public static let templateUnsupported: Self = "folio.templates.unsupported"
  /// The template's kind does not allow what was asked, such as blocks from a database template.
  public static let templateWrongVariant: Self = "folio.templates.wrong_variant"
  /// The place cannot take what the template makes.
  public static let templateWrongPlace: Self = "folio.templates.wrong_place"
  public static let templatePageLocked: Self = "folio.templates.page_locked"
  /// The synced block would show itself, directly or through others.
  public static let templateSyncedLoop: Self = "folio.templates.synced_loop"
  /// None of the blocks asked for are on the page.
  public static let templateNothingSelected: Self = "folio.templates.nothing_selected"

  public static let answerRequired: Self = "folio.templates.answer_required"
  public static let answerNotNumber: Self = "folio.templates.answer_not_number"
  public static let answerNotDate: Self = "folio.templates.answer_not_date"
  public static let answerNotChoice: Self = "folio.templates.answer_not_choice"

  public static let formKeyInvalid: Self = "folio.templates.key_invalid"
  public static let formKeyReserved: Self = "folio.templates.key_reserved"
  public static let formKeyTaken: Self = "folio.templates.key_taken"
  public static let formChoicesMissing: Self = "folio.templates.choices_missing"
  public static let formChoiceTaken: Self = "folio.templates.choice_taken"

  /// A template that repeats has to answer its own form: a question has no usable default.
  public static let recurrenceNeedsDefaults: Self = "folio.templates.recurrence_needs_defaults"
  /// Reusable blocks make no page.
  public static let recurrenceNotAllowed: Self = "folio.templates.recurrence_not_allowed"
  /// The rule ends before its first day.
  public static let recurrenceNeverDue: Self = "folio.templates.recurrence_never_due"
}

extension FolioError {
  static func templateContentAbsent(_ id: TemplateID) -> FolioError { FolioError(.templateContentAbsent, "The page of template \(id) is not in the workspace.") }
  static func templateUnsupported(_ id: TemplateID) -> FolioError { FolioError(.templateUnsupported, "Template \(id) is of a kind this version does not know.") }
  static func templateWrongPlace(_ reason: String) -> FolioError { FolioError(.templateWrongPlace, reason) }

  static func templateWrongVariant(_ template: TemplateRecord, for purpose: String) -> FolioError {
    FolioError(.templateWrongVariant, "A \(template.variant.rawValue) template cannot be used for \(purpose).")
  }

  static func templatePageLocked(_ page: PageID) -> FolioError { FolioError(.templatePageLocked, "Page \(page) is locked.") }

  static func templateSyncedLoop(_ template: TemplateID, on page: PageID) -> FolioError {
    FolioError(.templateSyncedLoop, "Page \(page) is shown by template \(template), which would show itself there.")
  }

  static func formProblem(_ problem: FormProblem) -> FolioError { FolioError(problem.reason, "Question \(problem.index + 1), \"\(problem.key)\": \(problem.reason.rawValue)") }
}
