# Importing expenses into Shadow Accrue

Shadow Accrue imports expenses from one JSON file. The file is meant to be written by a coding agent such as Claude or Codex from bank statements, exports
or receipts the owner gives it; nothing stops a script or a person from writing one.

## The steps

1. In Shadow Accrue, open Settings › Import Expenses (or the More menu in Expenses) and tap Copy Instructions. They hold the format below, the rules, and
   the owner's own currencies and category names.
2. Give the instructions and the statements to the agent. It writes `accrue-expenses.json`. The statements go to the agent under its own terms;
   Shadow Accrue sends nothing.
3. Tap Choose File…, check what the file holds, and import. Undo Import is offered until the screen is left.

## The format

```json
{
  "format": "com.shadow.apps.accrue.expenses",
  "version": 1,
  "expenses": [
    {
      "reference": "mybank-2026-11-03-000123",
      "date": "2026-11-03",
      "amount": "42.50",
      "currency": "EUR",
      "category": "groceries",
      "merchant": "Market Hall",
      "note": "Weekly shop"
    },
    { "date": "2026-11-04", "amount": "1249.50", "currency": "INR", "merchant": "Metro Cash & Carry" }
  ]
}
```

| Member | Required | Value |
| ------ | -------- | ----- |
| `date` | yes | The day of the purchase, `YYYY-MM-DD`, from 1970-01-01 to today in the account's time zone. |
| `amount` | yes | Above zero, `.` before the decimals, no thousands separators, sign or symbol, no more decimals than the currency has. A string; a plain JSON number is read too. |
| `currency` | yes | The ISO 4217 code of the account the money left. |
| `category` | no | A category's key or name, in any case. One the owner doesn't have goes in Uncategorized. |
| `merchant` | no | At most 200 characters. |
| `note` | no | At most 1,000 characters; may hold line breaks. |
| `reference` | no | The bank's transaction id, at most 200 characters, unique in the file for its currency. |

A file holds at most 10,000 expenses and 10,000,000 bytes. Members not listed here are ignored. A change of meaning raises `version`.

### JSON Schema

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "title": "Shadow Accrue expenses",
  "type": "object",
  "required": ["format", "version", "expenses"],
  "properties": {
    "format": { "const": "com.shadow.apps.accrue.expenses" },
    "version": { "const": 1 },
    "expenses": {
      "type": "array",
      "minItems": 1,
      "maxItems": 10000,
      "items": {
        "type": "object",
        "required": ["date", "amount", "currency"],
        "properties": {
          "reference": { "type": ["string", "null"], "maxLength": 200 },
          "date": { "type": "string", "format": "date" },
          "amount": { "type": ["string", "number"], "pattern": "^[0-9]+(\\.[0-9]+)?$", "exclusiveMinimum": 0 },
          "currency": { "type": "string", "pattern": "^[A-Za-z]{3}$" },
          "category": { "type": ["string", "null"], "maxLength": 200 },
          "merchant": { "type": ["string", "null"], "maxLength": 200 },
          "note": { "type": ["string", "null"], "maxLength": 1000 }
        }
      }
    }
  }
}
```

## What the app does with a file

- **Currencies.** Nothing is converted. An expense needs a budget in its currency; for one without, the review offers to add a monthly budget without a
  limit, and leaves the expenses out when that is turned off. A purchase abroad belongs in the account's currency, at the amount the statement shows.
- **Importing twice.** An expense is known by its currency and `reference`, or without one by its date, amount, currency and merchant and how many like it
  came before in the file. One already imported is skipped, one deleted since comes back only when asked for, and one that matches the date, amount and
  currency of an expense logged by hand is held back as a possible duplicate.
- **Mistakes.** An expense that can't be read is left out and listed, and Copy Problems for Your Agent copies what to correct. Importing the corrected file adds
  only what is missing. A file that isn't this format is refused whole.
- **Closed months.** An expense dated in a month that has closed is added, but what that month saved stays as it was.
