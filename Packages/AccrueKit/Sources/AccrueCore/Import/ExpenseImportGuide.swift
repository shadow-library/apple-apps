import Foundation

/// The instructions an owner hands a coding agent, beside their statements, to get a file this app imports. They are for the agent, so they are in English.
public enum ExpenseImportGuide {
  public static func text(today: LocalDate, currencies: [CurrencyCode], categories: [CategoryEntry]) -> String {
    let budgeted = currencies.isEmpty ? "none yet" : currencies.map(\.code).joined(separator: ", ")
    let example = currencies.first?.code ?? "EUR"
    return """
      # Convert my expenses to a Shadow Accrue import file

      Read the statements, exports, receipts or notes I give you and write every expense in them to one JSON file, `accrue-expenses.json`, that I will import into Shadow Accrue.

      ## Format

      ```json
      {
        "format": "\(ExpenseImportFormat.identifier)",
        "version": \(ExpenseImportFormat.version),
        "expenses": [
          {
            "reference": "mybank-2026-11-03-000123",
            "date": "2026-11-03",
            "amount": "42.50",
            "currency": "\(example)",
            "category": "groceries",
            "merchant": "Market Hall",
            "note": "Weekly shop"
          }
        ]
      }
      ```

      | Member | Required | Value |
      | --- | --- | --- |
      | `date` | yes | The day of the purchase, `YYYY-MM-DD`, not after \(today). |
      | `amount` | yes | A string above zero with `.` before the decimals, no thousands separators, sign or symbol: `"1249.50"`. No more decimals than the currency has. |
      | `currency` | yes | The three-letter ISO 4217 code of the account the money left. |
      | `category` | no | One of the keys listed below. Leave it out when unsure. |
      | `merchant` | no | Who was paid, tidied up from the statement line, at most \(ExpenseImportFormat.maximumMerchantLength) characters. |
      | `note` | no | Anything worth keeping, at most \(ExpenseImportFormat.maximumNoteLength) characters. |
      | `reference` | no | The bank's own transaction id, prefixed with the account so it is unique in the file, at most \(ExpenseImportFormat.maximumReferenceLength) characters. |

      My budgets are in these currencies: \(budgeted).

      Categories:

      \(categories.map(line).joined(separator: "\n"))

      ## Rules

      1. Use the amount and currency the account was charged. For a purchase abroad that is the converted amount on the statement, never the foreign one; put the foreign amount in `note` if it helps. Never convert an amount yourself.
      2. Include only money spent. Leave out income, refunds, transfers between my own accounts, credit card repayments and pending or declined transactions, and tell me what you left out.
      3. Never guess a date or an amount. If one cannot be read, leave the expense out and tell me.
      4. Give a `reference` only when the source has an id for the transaction, and always build it the same way, so that a later file covering the same days does not import an expense twice. Never number the rows yourself.
      5. Keep card numbers, account numbers and other people's details out of every member.
      6. One file holds at most \(ExpenseImportFormat.maximumExpenses) expenses. Write more files if there are more.

      Before you finish, parse the file to check it is valid JSON, and tell me the number of expenses and the total in each currency so I can compare them with my statements.

      """
  }

  /// What the agent has to mend, for the owner to paste back to it.
  public static func corrections(_ problems: [ExpenseImportProblem]) -> String {
    """
    Shadow Accrue cannot import these expenses. Correct them and write the whole file again. The numbers count the "expenses" array from 1.

    \(problems.map { "- Expense \($0.position): \(explanation($0.reason))" }.joined(separator: "\n"))

    """
  }

  private static func line(_ category: CategoryEntry) -> String {
    let label = category.label.map { $0.components(separatedBy: .newlines).joined(separator: " ") }
    let meaning = category.key == MoneyBook.uncategorised ? "none of the others" : category.key.key == "subs" ? "subscriptions" : label
    return meaning.map { "- `\(category.key)`: \($0)" } ?? "- `\(category.key)`"
  }

  private static func explanation(_ reason: ExpenseImportProblem.Reason) -> String {
    switch reason {
    case .notAnObject: "it is not a JSON object."
    case .missing(let member): "`\(member.rawValue)` is missing."
    case .wrongType(let member): "`\(member.rawValue)` has the wrong JSON type; it must be a string."
    case .tooLong(let member, let maximum): "`\(member.rawValue)` is longer than \(maximum) characters."
    case .invalidDate(let text): "`date` is \"\(text)\", not a YYYY-MM-DD date."
    case .dateInFuture(let date): "`date` is \(date), which is in the future."
    case .dateTooEarly(let date): "`date` is \(date), before \(ExpenseImportFormat.earliestDate)."
    case .unknownCurrency(let text): "`currency` is \"\(text)\", not an ISO 4217 code."
    case .amount(let refusal): "`amount` cannot be read. \(refusal.errorDescription ?? refusal.code)"
    case .repeatedReference(let reference): "`reference` \"\(reference)\" is already used by an earlier expense in the file."
    }
  }
}
