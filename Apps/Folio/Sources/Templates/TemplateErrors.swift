import FolioCore
import Foundation
import ShadowAppShell

nonisolated enum TemplateErrors {
  static let headline: FolioErrors.Headline = { code in
    switch code {
    case .templateContentAbsent: String(localized: "The content of this template hasn’t arrived on this device yet.", table: "Templates")
    case .templateUnsupported: String(localized: "A newer version of Shadow Folio made this template. Update the app to use it.", table: "Templates")
    case .templateWrongVariant: String(localized: "This kind of template can’t be used here.", table: "Templates")
    case .templateWrongPlace: String(localized: "This place can’t take what the template makes.", table: "Templates")
    case .templatePageLocked: String(localized: "This page is locked. Unlock it to change it.", table: "Templates")
    case .templateSyncedLoop: String(localized: "This block would show itself here.", table: "Templates")
    case .templateNothingSelected: String(localized: "The blocks you chose aren’t on the page anymore.", table: "Templates")
    case .answerRequired: String(localized: "This question needs an answer.", table: "Templates")
    case .answerNotNumber: String(localized: "Enter a number.", table: "Templates")
    case .answerNotDate: String(localized: "Enter a date.", table: "Templates")
    case .answerNotChoice: String(localized: "Choose one of the answers.", table: "Templates")
    case .formKeyInvalid: String(localized: "Use letters, digits and underscores, 40 at most.", table: "Templates")
    case .formKeyReserved: String(localized: "This name is a variable already.", table: "Templates")
    case .formKeyTaken: String(localized: "Another question has this name.", table: "Templates")
    case .formChoicesMissing: String(localized: "Add at least one choice.", table: "Templates")
    case .formChoiceTaken: String(localized: "A choice is listed twice.", table: "Templates")
    case .recurrenceNeedsDefaults: String(localized: "A template that repeats needs a default for each required question.", table: "Templates")
    case .recurrenceNotAllowed: String(localized: "A reusable block can’t repeat.", table: "Templates")
    case .recurrenceNeverDue: String(localized: "It ends before its first day.", table: "Templates")
    default: nil
    }
  }

  /// A problem with an answer or a question, worded for the line under its field.
  @MainActor
  static func words(_ reason: FolioError.Code) -> String { headline(reason) ?? PresentedError.genericHeadline }
}
