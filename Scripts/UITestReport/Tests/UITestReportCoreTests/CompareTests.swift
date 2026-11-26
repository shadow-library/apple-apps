import Foundation
import Testing

@testable import UITestReportCore

@Suite("Screenshot diff", TestTimeLimit.quick)
struct ImageDiffTests {
  private let comparer = PixelScreenshotComparer()

  @Test func shouldClassifyByTheShareOfDifferingPixels() {
    let tolerance = DiffTolerance(channel: 16, fraction: 0.01)

    #expect(tolerance.classify(differing: 0, total: 100) == .matching)
    #expect(tolerance.classify(differing: 1, total: 100) == .matching)
    #expect(tolerance.classify(differing: 2, total: 100) == .changed(fraction: 0.02, wroteDiff: false))
    #expect(tolerance.classify(differing: 0, total: 0) == .unreadable)
  }

  @Test func shouldMatchIdenticalAndBarelyShiftedScreenshots() throws {
    let directory = try TemporaryDirectory()
    let current = try Pixels.png(Pixels.image(width: 40, height: 40, fill: (200, 200, 200)), in: directory, at: "a.png")
    let same = try Pixels.png(Pixels.image(width: 40, height: 40, fill: (200, 200, 200)), in: directory, at: "b.png")
    let tinted = try Pixels.png(Pixels.image(width: 40, height: 40, fill: (205, 200, 196)), in: directory, at: "c.png")

    #expect(comparer.compare(current: current, baseline: same, diffOutput: directory.url.appending(path: "d1.png")) == .matching)
    #expect(comparer.compare(current: current, baseline: tinted, diffOutput: directory.url.appending(path: "d2.png")) == .matching)
    #expect(!directory.exists("d1.png"))
  }

  @Test func shouldReportAChangedRegionAndDrawItInRed() throws {
    let directory = try TemporaryDirectory()
    let current = try Pixels.png(Pixels.image(width: 40, height: 40, fill: (255, 255, 255), block: (4, (0, 0, 0))), in: directory, at: "a.png")
    let baseline = try Pixels.png(Pixels.image(width: 40, height: 40, fill: (255, 255, 255)), in: directory, at: "b.png")
    let output = directory.url.appending(path: "diff/a.png")

    let result = comparer.compare(current: current, baseline: baseline, diffOutput: output)

    #expect(result == .changed(fraction: 16.0 / 1600.0, wroteDiff: true))
    let overlay = try #require(RGBAImage.load(output))
    #expect(Array(overlay.pixels[0..<4]) == [255, 0, 0, 255])
    let untouched = (39 * 40 + 39) * 4
    #expect(Array(overlay.pixels[untouched..<untouched + 4]) == [255, 255, 255, 255])
  }

  @Test func shouldReportAScreenshotOfAnotherSize() throws {
    let directory = try TemporaryDirectory()
    let current = try Pixels.png(Pixels.image(width: 40, height: 30, fill: (0, 0, 0)), in: directory, at: "a.png")
    let baseline = try Pixels.png(Pixels.image(width: 40, height: 40, fill: (0, 0, 0)), in: directory, at: "b.png")

    #expect(
      comparer.compare(current: current, baseline: baseline, diffOutput: directory.url.appending(path: "d.png"))
        == .resized(from: PixelSize(width: 40, height: 40), to: PixelSize(width: 40, height: 30)))
  }

  @Test func shouldReportAnUnreadableScreenshot() throws {
    let directory = try TemporaryDirectory()
    try directory.write(Data("not a png".utf8), to: "a.png")
    let baseline = try Pixels.png(Pixels.image(width: 4, height: 4, fill: (0, 0, 0)), in: directory, at: "b.png")

    #expect(comparer.compare(current: directory.url.appending(path: "a.png"), baseline: baseline, diffOutput: directory.url.appending(path: "d.png")) == .unreadable)
  }
}

@Suite("RunComparer", TestTimeLimit.quick)
struct RunComparerTests {
  private let baselineID = "20261125-090000-a857a27"

  private func compare(
    current: [DeviceReport], baseline: [DeviceReport], screenshots: [String: ScreenshotComparison] = [:], currentFilter: [String] = [],
    baselineFilter: [String] = [], in directory: TemporaryDirectory? = nil
  ) throws -> BaselineComparison {
    let root = try directory ?? TemporaryDirectory()
    let comparer = RunComparer(
      currentDirectory: root.url.appending(path: "current"), baselineDirectory: root.url.appending(path: "baseline"), screenshots: ScriptedScreenshots(results: screenshots))
    return comparer.compare(
      current: Sample.report(devices: current, flowsFilter: currentFilter), baseline: Sample.report(runID: baselineID, devices: baseline, flowsFilter: baselineFilter))
  }

  @Test func shouldFindNothingWhenEveryOutcomeScreenshotAndAuditMatches() throws {
    let flow = Sample.flow("a", steps: [Sample.step(1, "Open", screenshot: "shots/phone/a/01-open.png")])
    let comparison = try compare(current: [Sample.device(.phone, flows: [flow])], baseline: [Sample.device(.phone, flows: [flow])])

    #expect(comparison.changes.isEmpty)
    #expect(comparison.uncomparedDevices.isEmpty)
    #expect(comparison.runID == baselineID)
  }

  @Test func shouldListAChangedOutcomeAtTheFlowAndTheStep() throws {
    let before = Sample.flow("a", steps: [Sample.step(1, "Open")])
    let after = Sample.flow("a", outcome: .failed, steps: [Sample.step(1, "Open", outcome: .failed)])
    let comparison = try compare(current: [Sample.device(.phone, flows: [after])], baseline: [Sample.device(.phone, flows: [before])])

    let change = try #require(comparison.changes.first)
    #expect(change.delta == .changed)
    #expect(change.outcome == OutcomeDelta(from: .passed, to: .failed))
    #expect(change.steps.map(\.deltas) == [[.outcome(OutcomeDelta(from: .passed, to: .failed))]])
  }

  @Test func shouldMatchStepsByTitleSoAnInsertedStepIsTheOnlyChange() throws {
    let before = Sample.flow("a", steps: [Sample.step(1, "Open"), Sample.step(2, "Save")])
    let after = Sample.flow("a", steps: [Sample.step(1, "Open"), Sample.step(2, "Type"), Sample.step(3, "Save")])
    let comparison = try compare(current: [Sample.device(.phone, flows: [after])], baseline: [Sample.device(.phone, flows: [before])])

    #expect(comparison.changes.first?.steps.map(\.title) == ["Type"])
    #expect(comparison.changes.first?.steps.first?.deltas == [.added])
  }

  @Test func shouldListARemovedStep() throws {
    let before = Sample.flow("a", steps: [Sample.step(1, "Open"), Sample.step(2, "Save")])
    let after = Sample.flow("a", steps: [Sample.step(1, "Open")])
    let comparison = try compare(current: [Sample.device(.phone, flows: [after])], baseline: [Sample.device(.phone, flows: [before])])

    #expect(comparison.changes.first?.steps.map(\.deltas) == [[.removed]])
  }

  @Test func shouldCopyTheAcceptedScreenshotAndLinkTheDiffOfAChangedScreenshot() throws {
    let directory = try TemporaryDirectory()
    try directory.write(Data("png".utf8), to: "baseline/shots/phone/a/01-open.png")
    let step = Sample.step(1, "Open", screenshot: "shots/phone/a/01-open.png")
    let flow = Sample.flow("a", steps: [step])
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [flow])], baseline: [Sample.device(.phone, flows: [flow])], screenshots: ["01-open.png": .changed(fraction: 0.2, wroteDiff: true)],
      in: directory)

    let change = try #require(comparison.changes.first?.steps.first)
    #expect(change.deltas == [.screenshot(.changed(fraction: 0.2))])
    #expect(change.screenshot == "shots/phone/a/01-open.png")
    #expect(change.baselineScreenshot == "baseline/phone/a/01-open.png")
    #expect(change.diffImage == "diff/phone/a/01-open.png")
    #expect(directory.exists("current/baseline/phone/a/01-open.png"))
  }

  @Test func shouldReportAScreenshotThatAppearedOrWentMissing() throws {
    let with = Sample.flow("a", steps: [Sample.step(1, "Open", screenshot: "shots/phone/a/01-open.png")])
    let without = Sample.flow("a", steps: [Sample.step(1, "Open")])

    let appeared = try compare(current: [Sample.device(.phone, flows: [with])], baseline: [Sample.device(.phone, flows: [without])])
    let missing = try compare(current: [Sample.device(.phone, flows: [without])], baseline: [Sample.device(.phone, flows: [with])])

    #expect(appeared.changes.first?.steps.first?.deltas == [.screenshot(.added)])
    #expect(missing.changes.first?.steps.first?.deltas == [.screenshot(.removed)])
  }

  @Test func shouldListAuditIssuesThatAppearedAndWentAway() throws {
    let contrast = FlowManifestRecord.AuditIssue(kind: "contrast", description: "Low contrast", element: "Button Next")
    let clipped = FlowManifestRecord.AuditIssue(kind: "text-clipped", description: "Clipped", element: nil)
    let before = Sample.flow("a", steps: [Sample.step(1, "Open", audit: [contrast])])
    let after = Sample.flow("a", steps: [Sample.step(1, "Open", audit: [clipped])])
    let comparison = try compare(current: [Sample.device(.phone, flows: [after])], baseline: [Sample.device(.phone, flows: [before])])

    #expect(comparison.changes.first?.steps.first?.deltas == [.audit(added: ["text-clipped: Clipped"], removed: ["contrast: Low contrast (Button Next)"])])
  }

  @Test func shouldListAFlowTheAcceptedRunDidNotHaveAndOneThisRunDropped() throws {
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [Sample.flow("a"), Sample.flow("new")])], baseline: [Sample.device(.phone, flows: [Sample.flow("a"), Sample.flow("gone")])])

    #expect(comparison.changes.map(\.key) == ["new", "gone"])
    #expect(comparison.changes.map(\.delta) == [.added, .removed])
    #expect(comparison.flowSets == .complete)
  }

  @Test func shouldNotCallAFlowRemovedWhenThisRunUsedAFilter() throws {
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [Sample.flow("new")])], baseline: [Sample.device(.phone, flows: [Sample.flow("gone")])], currentFilter: ["money"])

    #expect(comparison.changes.map(\.key) == ["new"])
    #expect(comparison.changes.map(\.delta) == [.added])
    #expect(comparison.flowSets == FlowSetComparison(addedFlows: true, removedFlows: false))
  }

  @Test func shouldNotCallAFlowAddedWhenTheAcceptedRunUsedAFilter() throws {
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [Sample.flow("new")])], baseline: [Sample.device(.phone, flows: [Sample.flow("gone")])], baselineFilter: ["money"])

    #expect(comparison.changes.map(\.key) == ["gone"])
    #expect(comparison.changes.map(\.delta) == [.removed])
    #expect(comparison.flowSets == FlowSetComparison(addedFlows: false, removedFlows: true))
  }

  @Test func shouldMatchAFlowThatLostItsManifestByItsTest() throws {
    let crashed = FlowReport(key: "test:Flows/testa", flowID: nil, title: "testa()", testIdentifier: "Flows/testa()", outcome: .failed)
    let before = Sample.flow("a", steps: [Sample.step(1, "Open"), Sample.step(2, "Save")])
    let comparison = try compare(current: [Sample.device(.phone, flows: [crashed])], baseline: [Sample.device(.phone, flows: [before])])

    let change = try #require(comparison.changes.first)
    #expect(comparison.changes.count == 1)
    #expect(change.delta == .changed)
    #expect(change.outcome == OutcomeDelta(from: .passed, to: .failed))
    #expect(change.steps.isEmpty)
  }

  @Test func shouldPreferTheSameKeyOverTheSameTest() throws {
    let renamed = Sample.flow("b")
    var same = Sample.flow("a")
    same.testIdentifier = renamed.testIdentifier
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [same, renamed])], baseline: [Sample.device(.phone, flows: [Sample.flow("a"), Sample.flow("b")])])

    #expect(comparison.changes.isEmpty)
  }

  @Test func shouldLeaveADeviceUncomparedWhenEitherRunHasNoResultsForIt() throws {
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [Sample.flow("a")]), Sample.device(.mac, status: .noResults(reason: "build failed"), flows: [])],
      baseline: [Sample.device(.phone, status: .timedOut, flows: [Sample.flow("b")])])

    #expect(comparison.changes.isEmpty)
    #expect(comparison.uncomparedDevices == [.phone, .mac])
  }

  @Test func shouldCompareEachDeviceOnlyWithItself() throws {
    let comparison = try compare(
      current: [Sample.device(.phone, flows: [Sample.flow("a")]), Sample.device(.mac, flows: [Sample.flow("a", outcome: .failed)])],
      baseline: [Sample.device(.phone, flows: [Sample.flow("a")]), Sample.device(.mac, flows: [Sample.flow("a")])])

    #expect(comparison.changes.map(\.device) == [.mac])
  }
}

@Suite("RunRetention", TestTimeLimit.quick)
struct RunRetentionTests {
  private func ids(_ count: Int) -> [String] { (1...count).map { String(format: "20261126-1000%02d-f042187", $0) } }

  @Test func shouldKeepTheNewestRunsAndTheAcceptedOne() {
    let index = ids(13)
    let selection = RunRetention.select(index: index, accepted: index[0], keep: 10)

    #expect(selection.deleted == [index[1], index[2]])
    #expect(selection.kept == [index[0]] + Array(index[3...]))
  }

  @Test func shouldDeleteNothingWhileTheIndexIsShort() {
    #expect(RunRetention.select(index: ids(4), accepted: nil, keep: 10).deleted.isEmpty)
  }

  @Test func shouldNeverDeleteANameThatIsNotARunID() {
    let selection = RunRetention.select(index: ["..", "/", "accepted"] + ids(12), accepted: nil, keep: 10)

    #expect(selection.deleted == Array(ids(12).prefix(2)))
    #expect(selection.kept.prefix(3) == ["..", "/", "accepted"])
  }

  @Test func shouldDeleteOnlyIndexedRunDirectoriesOnDisk() throws {
    let directory = try TemporaryDirectory()
    let index = ids(3)
    for id in index { try directory.write(Data(), to: "\(id)/manifest.json") }
    try directory.write(Data(), to: "20261126-000000-0000000/manifest.json")
    try (index.joined(separator: "\n") + "\n").write(to: directory.url.appending(path: RunRetention.indexFileName), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(atPath: directory.url.appending(path: "accepted").path(percentEncoded: false), withDestinationPath: index[0])

    let selection = try RunRetention.prune(appDirectory: directory.url, keep: 1)

    #expect(selection.deleted == [index[1]])
    #expect(directory.exists(index[0]))
    #expect(!directory.exists(index[1]))
    #expect(directory.exists(index[2]))
    #expect(directory.exists("20261126-000000-0000000"))
    let rewritten = try String(contentsOf: directory.url.appending(path: RunRetention.indexFileName), encoding: .utf8)
    #expect(RunRetention.parseIndex(rewritten) == [index[0], index[2]])
  }

  @Test func shouldNotFollowALinkNamedLikeARun() throws {
    let directory = try TemporaryDirectory()
    let outside = try TemporaryDirectory()
    try outside.write(Data(), to: "keep.txt")
    let index = ids(2)
    try FileManager.default.createSymbolicLink(
      atPath: directory.url.appending(path: index[0]).path(percentEncoded: false), withDestinationPath: outside.url.path(percentEncoded: false))
    try (index.joined(separator: "\n")).write(to: directory.url.appending(path: RunRetention.indexFileName), atomically: true, encoding: .utf8)

    _ = try RunRetention.prune(appDirectory: directory.url, keep: 1)

    #expect(outside.exists("keep.txt"))
  }
}
