# Fixtures

Expected outputs the Novel Forge core is checked against.

- Fixtures live in `Packages/NovelForgeKit/Fixtures/<area>/`, outside every target, so SwiftPM ignores them.
- They are committed and frozen: the tests are their only reader, and a change of behaviour edits the fixture and its test together. No machine path appears in a fixture.
- Tests read fixtures through `FixtureFile` (`Tests/NovelForgeCoreTests/Support/FixtureFile.swift`).
- `uitest-scenarios/` holds the fingerprint of each `NovelForgeUITestScenario`, recorded by `NovelForgeUITestScenarioTests` (`NOVELFORGE_UITEST_SCENARIOS_RECORD=1`).
