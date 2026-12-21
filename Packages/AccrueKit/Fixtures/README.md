# Fixtures

Expected outputs the Shadow Accrue core is checked against.

- They live outside every target, so SwiftPM ignores them, and only the tests read them.
- They are committed and frozen: a change of behaviour edits the fixture and its test together. No machine path appears in one.

## calendar

- `time.json` holds civil dates from 1900 to 2100, and `subscription.json` every subscription frequency and billing day.
- `zones.json` holds fields, offsets, local minutes, day starts and day lengths around every transition of 20 zones from 2015 to 2030. Case ids name the zone and input, so they stay stable.
- `zone-exclusions.json` lists the zone cases where Foundation's `TimeZone` disagrees with the recorded ICU answer, each with its reason; the tests skip those. After an OS update the zone vectors can fail, and the message names the mismatching ids. Confirm each is a time-zone-data difference, add it with a reason and update `tzdata` and `count`. A change an older system lacks is skipped only there, by asking the system for it (`MoroccoZoneChange`).
- `divergences.json` lists `epochDayOf` for years 0 to 99, which the recorded arithmetic read as 1900 to 1999. The tests check the exact value.

## finance

- `currencies.json` holds the accepted codes and exponents.
- `monthly-equivalent.json`, `cycle.json` and `budget.json` hold subscriptions' monthly equivalents, sequences of confirmed cycles, and standings of a monthly budget, whose expenses in other currencies never count.
- `divergences.json` lists every case where the recorded output differs from the exact model, with its reason. The tests assert the exact value for each.

## schema

- `registry-v<N>.json` is `AccrueSchema.registry` at version N as its canonical description. A frozen file never changes: to add kinds or fields, raise `AccrueSchema.version`, save the new description beside it and list it in `AccrueSchemaTests`.

## uitest-scenarios

- `<scenario>.sha256` is the digest of what `AccrueUITestScenario` seeds, without clocks. After a change that is meant, record it again:

```sh
ACCRUE_UITEST_SCENARIOS_RECORD=1 swift test --package-path Packages/AccrueKit --filter AccrueUITestScenarioFingerprintTests
```
