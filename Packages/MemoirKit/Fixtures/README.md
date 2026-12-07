# Fixtures

Expected outputs the Memoir core is checked against.

- Fixtures live in `Packages/MemoirKit/Fixtures/<area>/`, outside every target, so SwiftPM ignores them.
- They are committed and frozen: the tests are their only reader, and a change of behaviour edits the fixture and its test together. Only `money/` still has a generator.
- No machine path appears in a fixture.

## rules

- Each `<rule>.json` maps a rule function to its cases, one per line: `{"id", "input", "output"}`.
- `divergences.json` lists every case where the recorded float result differs from an exact rational model of the same rule (decimal constants read as exact decimals, a fractional field agreeing only when the float is the nearest double to the exact value), with the fields that differ and the exact output, fractions written `{"fraction": [n, d]}`. Rules with no fractional arithmetic are their own exact model.
- `ruleset-v1.json` is `Ruleset.v1` in exact units, as canonical JSON with its SHA-256.
- `ruleset-v2.json` is `Ruleset.v2`: v1's tables plus the `money` rules from `money-v2.ts` (the standard intensity's daily log, close outcomes, goal milestones and goal purchase, and the logging window, week and coverage constants); for low and high intensity XP, coins, fines and debuff days are multiplied by `intensityScale` (thousandths) and the exact product rounded half up, and debuff multipliers do not scale. `RulesetTests` pins both files by hash, and v1's bytes never change.

## calendar

- Civil dates from 1900 to 2100 (`time.json`), recurrence rules with real and made-up cursors (`recurrence.json`), and every subscription frequency and billing day (`subscription.json`).
- `zones.json` holds the zone cases, limited to a fixed list of 20 zones (half-hour and 45-minute offsets, midnight transitions, negative DST, abolished DST) and to 2015 to 2030: offsets and fields around every transition, local minutes on both sides of every gap and fold, day starts and lengths, `clampPerformedAt` and `accountToday`. Zone case ids name the zone and input, so they stay stable.
- `zone-exclusions.json` lists every zone case where Foundation's `TimeZone` disagrees with the recorded ICU answer, each with its reason, and the tests skip those. Checked against macOS 27.2.1 tzdata, it lists the America/Havana cases from 2026-11. After an OS update the zone vectors can fail; the failure message names the mismatching ids and their function. Confirm each is a tz-data difference (replay never reads `TimeZone`), add it with a reason and update `tzdata` and `count`, and rerun `swift test --package-path Packages/MemoirKit --filter IssueClockVector`. Never widen the zone list until every case passes.
- `divergences.json` lists `epochDayOf` for years 0 to 99, which the recorded arithmetic read as 1900 to 1999; the native civil arithmetic counts the real year. The tests check the exact value.
- Not represented, because the native code refuses these inputs: negative years and years past 9999 (`LocalDate` holds 0000 to 9999), a monthly day of month below 1 or a weekly rule without weekdays (`RecurrenceRule` throws), a minute of the day outside 0 to 1439 (`IssueClock.resolve` throws) and a billing day outside 1 to 31 (`SubscriptionCycle` throws).

## finance

- `conversion.json`: conversion over edge pairs, amounts and rates and a grid of every accepted currency into six home currencies, plus scripted provider answers that `RateFiller` replays.
- `monthly-equivalent.json`: a subscription's monthly equivalent for every frequency, amounts up to 2^53 − 1 and custom intervals including 0 and −3.
- `budget.json`: budget standings over converted expenses, and onboarding (a default-currency change clears the budget).
- `cycle.json`: sequences of cycle confirmations against one subscription, with the next due date, the last confirmed date, whether an expense was inserted, and its home amount after each step.
- `currencies.json`: the accepted codes and each one's exponent.
- `divergences.json` lists every case where the recorded output differs from the exact model, with its reason: `exponent e to f`, `float`, `beyond 64-bit minor units` (the native code reports overflow), `custom interval not positive` (the native code refuses it) and `latest confirmed cycle wins`. The tests assert that native equals the exact model for each listed case.
- Native behaviour the vectors do not exercise:
  - a device that already holds a cycle's expense, removed included, never writes it again when the cycle is confirmed again; the coin follows the confirm command either way;
  - a device that has not yet received a cycle's expense writes it again under the same derived id, but only the first-writer `cycle` seed (amount, date and category as the cycle wrote them, no note), the currency, the rate and the logging time, so it never restores an expense the owner deleted elsewhere or reverts edits made elsewhere (`FinanceConvergenceTests`);
  - an anchor date moved to or before the latest confirmed billing date is ignored, and the next due date stays the cycle after it;
  - an expense converts through the `mm_fx_rate` of its pair and day, the first writer's, even when its own locked rate came from a record that lost the merge.

## commands

- `commands.json` maps each command type to its cases, one per line: `{"id", "payload", "occurrence", "reference", "native", "reason"}`. `reference` is the recorded verdict; `native` is set, with a `reason`, only where the native code deliberately differs, and the tests compare with it, and with `reference` otherwise.
- The money commands (`money.noSpend`, `budget.closePeriod`, `goal.milestone`, `goal.bought`, ruleset v2) set `native` with the `MONEY` reason, and their `source` is `native`.
- `content.json` holds the refusals of content (names, the reason note, mood, calories, weight, billing day), which live in records here and are checked through `CommandContent` and `CommandIssuer.validate(text:for:)`.

## replay

- Each scenario is a list of native steps (payload with `@name` for an id, occurrence, instant, the zone's fixed offset) with each step's recorded status (`applied`, `superseded`, `rejected` with its kind, `refused` with its code, and the lock's advisory capacity). `seed.*` steps stand for what the day walk writes (an open day, a system miss, a pending Recovery, the open day ahead of the zone, a coin balance, a waiting Returner shield).
- Walk scenarios (`walk: true`) run the day walk before every step, with the catch-up limit at 90 days; a `horizon` step runs only the walk, and the settings steps stage the pending zone or intensity, or set the Returner threshold; the walk promotes a staged change on the next day it prepares. Native replay walks through `Replay.step` and `Replay.walk`, each step stamped with its own offset where it names one. Built-in metrics are named `@builtin-<name>`.
- `scenarios.json` holds one scenario per line with `expected.steps` and `expected.state`: the hero totals and trail (ledger keys naming the occurrence or day), logs, reschedules, streaks, shield uses, counters, achievements, titles, cosmetics, days (closed, intensity, HP, misses, momentum, Returner, lock, Comeback, Crown and its bank), the open day and last active date, Comeback events, Recovery quests (source and trigger logs), Returner events, metrics and quick-log rewards.

## money

```sh
bun Packages/MemoirKit/Fixtures/money/generate.ts
```

- Money in the game (ruleset v2) is native: every expected outcome is literal, worked out by hand from `rules/money-v2.ts` and ruleset v1's quest and quick-log tables, and each case carries the `reason` it holds.
- `vectors.json` holds one case per line: `{"id", "reason", "steps", "expected"}`. A step is a native payload with `@name` for an id (`at`, `type`, `payload`, an `occurrence` naming its quest without the `@`, `rulesetVersion` when it is not 2, and `clock` when it is delivered out of clock order); a `horizon` step only walks the days. `expected.steps` is each command's outcome as the whole log decides it (`applied`, `superseded`, or `refused` with the native code), and `expected.state` names only the members a case checks.
- `MoneyReplayVectorTests` runs each case through `Replay.step` and compares; a step clocked before one already taken replays every command so far from the start, as a device does from the checkpoint before it.

## guardrails

- `guardrails.json`: the guardrails' outcome over literal and seeded drafts, including the Unicode a JavaScript regex treats specially (Kelvin sign, dotted and dotless i, long s, fullwidth letters, NBSP, U+2028, zero-width joiners, astral characters), compared by its JSON text.
- `quotes.json`: verbatim-quote detection over literal cases, probes at the shingle edges and through the normalisation, and seeded outputs.
- `parse.json`: draft parsing for every seeded reply and literal edge cases (duplicate keys, wrong member types, non-objects), as the draft or `{"error": "AI_009"}`.
- `prompts.json` and `contract.json`: the prompt over two contexts (Unicode, control characters, decimals), the allowed kinds, the crisis answer and the system prompt.
