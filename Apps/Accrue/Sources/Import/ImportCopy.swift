import AccrueCore
import Foundation
import ShadowAppShell

enum ImportCopy {
  static func refusal(_ error: any Error) -> PresentedError {
    switch error {
    case let error as ExpenseImportError: PresentedError(headline: headline(error), detail: error.code)
    case let error as ExpenseImportSourceError:
      PresentedError(headline: String(localized: "The file couldn’t be opened. Save it to this device and try again.", table: "Import"), detail: error.code)
    default: MoneyErrors.read(error)
    }
  }

  private static func headline(_ error: ExpenseImportError) -> String {
    switch error {
    case .tooLarge(let maximum):
      let size = Int64(maximum).formatted(.byteCount(style: .file))
      return String(localized: "The file is larger than \(size). Ask your agent to split it into smaller files.", table: "Import")
    case .notJSON: return String(localized: "The file isn’t complete JSON. Ask your agent to check it and write it again.", table: "Import")
    case .wrongFormat:
      return String(localized: "This isn’t a Shadow Accrue expenses file. Give your agent the instructions above and ask it to write the file again.", table: "Import")
    case .unsupportedVersion:
      return String(localized: "This file’s version isn’t one this app reads. Give your agent the instructions above again.", table: "Import")
    case .empty: return String(localized: "There are no expenses in this file.", table: "Import")
    case .tooMany(let count, let maximum):
      return String(localized: "The file has \(count) expenses, and one file can hold \(maximum). Ask your agent to split it.", table: "Import")
    }
  }

  static func problem(_ problem: ExpenseImportProblem, locale: Locale) -> String {
    switch problem.reason {
    case .notAnObject: String(localized: "It isn’t an expense.", table: "Import")
    case .missing(let member): String(localized: "The \(name(member)) is missing.", table: "Import")
    case .wrongType(let member): String(localized: "The \(name(member)) isn’t in the right form.", table: "Import")
    case .tooLong(let member, let maximum): String(localized: "The \(name(member)) is longer than \(maximum) characters.", table: "Import")
    case .invalidDate(let text): String(localized: "“\(text)” isn’t a date like 2026-11-03.", table: "Import")
    case .dateInFuture(let date): String(localized: "\(MoneyDates.text(date, locale: locale)) is in the future.", table: "Import")
    case .dateTooEarly(let date): String(localized: "\(MoneyDates.text(date, locale: locale)) is too long ago.", table: "Import")
    case .unknownCurrency(let text): String(localized: "“\(text)” isn’t a currency code.", table: "Import")
    case .amount(.notAboveZero): String(localized: "The amount isn’t above zero.", table: "Import")
    case .amount: String(localized: "The amount can’t be read.", table: "Import")
    case .repeatedReference(let reference): String(localized: "The reference “\(reference)” is used twice.", table: "Import")
    }
  }

  static func days(_ days: ClosedRange<LocalDate>, locale: Locale) -> String {
    let first = MoneyDates.text(days.lowerBound, locale: locale)
    guard days.lowerBound != days.upperBound else { return first }
    return String(localized: "\(first) to \(MoneyDates.text(days.upperBound, locale: locale))", table: "Import")
  }

  static func done(_ result: ExpenseImportResult) -> String {
    let expenses = String(localized: "\(result.expenses.count) expenses imported.", table: "Import")
    guard !result.budgets.isEmpty else { return expenses }
    return [expenses, String(localized: "\(result.budgets.count) budgets added. Set their limits in Budgets.", table: "Import")].joined(separator: " ")
  }

  private static func name(_ member: ExpenseImportMember) -> String {
    switch member {
    case .reference: String(localized: "reference", table: "Import")
    case .date: String(localized: "date", table: "Import")
    case .amount: String(localized: "amount", table: "Import")
    case .currency: String(localized: "currency", table: "Import")
    case .category: String(localized: "category", table: "Import")
    case .merchant: String(localized: "merchant", table: "Import")
    case .note: String(localized: "note", table: "Import")
    }
  }
}
