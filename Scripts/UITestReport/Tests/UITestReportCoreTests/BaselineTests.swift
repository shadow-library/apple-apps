import Foundation
import Testing

@testable import UITestReportCore

@Suite("BlankFrame", TestTimeLimit.quick)
struct BlankFrameTests {
  @Test func shouldFindAOneColourFrameBlankAndADrawnOneNot() {
    #expect(BlankFrame.isBlank(Pixels.image(width: 50, height: 100, fill: (0, 0, 0))))
    #expect(BlankFrame.isBlank(Pixels.image(width: 50, height: 100, fill: (0, 0, 0), block: (8, (255, 255, 255)))))
    #expect(!BlankFrame.isBlank(Pixels.image(width: 50, height: 100, fill: (0, 0, 0), block: (20, (255, 255, 255)))))
    var indicator = Pixels.image(width: 50, height: 100, fill: (255, 255, 255))
    for offset in stride(from: 97 * 50 * 4 + 40, to: 97 * 50 * 4 + 160, by: 4) { indicator.pixels[offset] = 0 }
    #expect(BlankFrame.isBlank(indicator))
  }
}

@Suite("BlankFrame twins", TestTimeLimit.quick)
struct BlankFrameTwinTests {
  /// Flows judge blank frames with ShadowUITesting's copy, which this package cannot import; the two must keep one rule.
  @Test func shouldKeepTheSameThresholdsAsShadowUITesting() throws {
    let twin = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../../../Tuist/.build/checkouts/shadow-kit/Sources/ShadowUITesting/Capture/BlankFrame.swift").standardizedFileURL
    let source = try String(contentsOf: twin, encoding: .utf8)
    let constants = [
      "ignoredTopShare = \(BlankFrame.ignoredTopShare)", "ignoredBottomShare = \(BlankFrame.ignoredBottomShare)",
      "channelTolerance = \(BlankFrame.channelTolerance)", "strayShare = \(BlankFrame.strayShare)",
    ]
    for constant in constants { #expect(source.contains("public static let \(constant)\n"), "ShadowUITesting's BlankFrame lacks \(constant)") }
  }
}

@Suite("GoldenCheck", TestTimeLimit.quick)
struct GoldenCheckTests {
  private static let page = Pixels.image(width: 40, height: 20, fill: (250, 250, 250), block: (10, (20, 40, 200)))

  @Test func shouldShrinkARetinaShotByAveragingEachBlock() throws {
    let retina = Pixels.image(width: 4, height: 2, fill: (200, 0, 0), block: (1, (0, 0, 0)))
    let shrunk = try #require(GoldenCheck.shrink(retina, to: PixelSize(width: 2, height: 1)))
    #expect(Array(shrunk.pixels.prefix(4)) == [150, 0, 0, 255])
    #expect(Array(shrunk.pixels.suffix(4)) == [200, 0, 0, 255])
    #expect(GoldenCheck.shrink(retina, to: PixelSize(width: 3, height: 1)) == nil)
    #expect(GoldenCheck.shrink(retina, to: PixelSize(width: 2, height: 2)) == nil)
  }

  @Test func shouldMatchTheSamePageAtTwiceTheScaleAndCatchAChangedOne() throws {
    let directory = try TemporaryDirectory()
    let golden = try Pixels.png(Self.page, in: directory, at: "goldens/Button-light.png")
    let same = try Pixels.png(Pixels.image(width: 80, height: 40, fill: (250, 250, 250), block: (20, (20, 40, 200))), in: directory, at: "shots/Button-light.png")
    #expect(GoldenCheck.compare(shot: same, golden: golden, diffOutput: nil) == .matching(fraction: 0))

    let changed = try Pixels.png(Pixels.image(width: 80, height: 40, fill: (250, 250, 250), block: (30, (20, 40, 200))), in: directory, at: "shots/changed.png")
    let diff = directory.url.appending(path: "diffs/Button-light.png")
    guard case .changed(let fraction) = GoldenCheck.compare(shot: changed, golden: golden, diffOutput: diff) else {
      Issue.record("expected a change")
      return
    }
    #expect(fraction > GoldenCheck.tolerance.fraction)
    #expect(directory.exists("diffs/Button-light.png"))
  }

  @Test func shouldRefuseAMissingBlankOrOddlySizedShot() throws {
    let directory = try TemporaryDirectory()
    let golden = try Pixels.png(Self.page, in: directory, at: "goldens/a.png")
    #expect(GoldenCheck.compare(shot: directory.url.appending(path: "shots/a.png"), golden: golden, diffOutput: nil) == .missingShot)
    let blank = try Pixels.png(Pixels.image(width: 80, height: 40, fill: (0, 0, 0)), in: directory, at: "shots/blank.png")
    #expect(GoldenCheck.compare(shot: blank, golden: golden, diffOutput: nil) == .blankShot)
    #expect(GoldenCheck.accept(shot: blank, as: directory.url.appending(path: "goldens/blank.png")) == .blankShot)
    #expect(!directory.exists("goldens/blank.png"))
    let odd = try Pixels.png(Pixels.image(width: 50, height: 40, fill: (250, 250, 250), block: (20, (0, 0, 0))), in: directory, at: "shots/odd.png")
    #expect(GoldenCheck.compare(shot: odd, golden: golden, diffOutput: nil) == .wrongSize(PixelSize(width: 50, height: 40)))
  }

  @Test func shouldAcceptAShotAtTheGoldenSize() throws {
    let directory = try TemporaryDirectory()
    let size = GoldenCheck.goldenSize
    let shot = try Pixels.png(
      Pixels.image(width: size.width * 2, height: size.height * 2, fill: (250, 250, 250), block: (400, (0, 0, 0))), in: directory, at: "shots/Button-dark.png")
    let golden = directory.url.appending(path: "goldens/Button-dark.png")
    #expect(GoldenCheck.accept(shot: shot, as: golden) == .accepted)
    #expect(RGBAImage.load(golden)?.size == size)
    #expect(GoldenCheck.compare(shot: shot, golden: golden, diffOutput: nil) == .matching(fraction: 0))
  }
}

@Suite("AuditBaseline", TestTimeLimit.quick)
struct AuditBaselineTests {
  private static let contrast = FlowManifestRecord.AuditIssue(kind: "contrast", description: "Contrast nearly passed", element: "accrue.today.hero-card.hp")
  private static let clipped = FlowManifestRecord.AuditIssue(kind: "text-clipped", description: "Text clipped", element: nil)
  private static let hitRegion = FlowManifestRecord.AuditIssue(kind: "hit-region", description: "Hit area is too small", element: "accrue.today.add")

  private static func run(_ flows: [FlowReport], device: DeviceKind = .phone) -> RunReport {
    Sample.report(runID: "20261126-101500-f042187", devices: [Sample.device(device, flows: flows)])
  }

  private static func flow(_ key: String, outcome: Outcome = .passed, audits: [[FlowManifestRecord.AuditIssue]]) -> FlowReport {
    var flow = Sample.flow(key, outcome: outcome)
    flow.steps = audits.enumerated().map { Sample.step($0.offset + 1, "Step \($0.offset + 1)", audit: $0.element) }
    return flow
  }

  @Test func shouldFailOnlyOnIssuesTheBaselineDoesNotAccept() {
    let accepted = AuditBaseline(app: "Accrue").accepting(Self.run([Self.flow("accrue.today", audits: [[Self.contrast], [Self.clipped]])]))
    let later = Self.run([Self.flow("accrue.today", audits: [[Self.contrast, Self.hitRegion], [Self.contrast]])])

    let verdict = accepted.verdict(for: later)

    #expect(verdict.new.map(\.issue) == [AuditBaseline.Issue(Self.hitRegion)])
    #expect(verdict.gone.map(\.issue) == [AuditBaseline.Issue(Self.clipped)])
    #expect(accepted.verdict(for: Self.run([Self.flow("accrue.today", audits: [[Self.contrast], [Self.clipped]])])) == AuditBaseline.Verdict(new: [], gone: []))
  }

  @Test func shouldTreatEveryIssueOfAFlowTheBaselineDoesNotListAsNew() {
    let verdict = AuditBaseline(app: "Accrue").verdict(for: Self.run([Self.flow("accrue.money", audits: [[Self.contrast]])]))
    #expect(verdict.new == [AuditBaseline.Finding(device: .phone, flow: "accrue.money", issue: AuditBaseline.Issue(Self.contrast))])
  }

  @Test func shouldKeyAnIssueByItsElementOrElseItsDescription() {
    #expect(AuditBaseline.Issue(Self.contrast) == AuditBaseline.Issue(kind: "contrast", element: "accrue.today.hero-card.hp", description: nil))
    #expect(AuditBaseline.Issue(Self.clipped) == AuditBaseline.Issue(kind: "text-clipped", element: nil, description: "Text clipped"))
  }

  @Test func shouldIgnoreSkippedFlowsAndKeepFlowsAndDevicesTheRunDidNotAudit() throws {
    let base = AuditBaseline(app: "Accrue").accepting(Self.run([Self.flow("accrue.mac-only", audits: [[Self.contrast]])], device: .mac))
    let merged = base.accepting(Self.run([Self.flow("accrue.today", audits: [[]]), Self.flow("accrue.skipped", outcome: .skipped, audits: [[Self.clipped]])]))

    #expect(merged.devices["mac"]?["accrue.mac-only"] == [AuditBaseline.Issue(Self.contrast)])
    #expect(merged.devices["phone"]?["accrue.today"] == [])
    #expect(merged.devices["phone"]?["accrue.skipped"] == nil)
    #expect(try AuditBaseline.decode(merged.jsonData()) == merged)
    #expect(throws: ReportError.self) { try AuditBaseline.decode(Data(#"{"version":2,"app":"Accrue","devices":{}}"#.utf8)) }
  }
}

@Suite("Variant baselines", TestTimeLimit.quick)
struct VariantBaselineTests {
  @Test func shouldKeepTheRunEveryAcceptedLinkPointsAt() throws {
    let directory = try TemporaryDirectory()
    let index = (0..<4).map { "20261126-10150\($0)-f042187" }
    for id in index { try directory.write(Data(), to: "\(id)/manifest.json") }
    try (index.joined(separator: "\n") + "\n").write(to: directory.url.appending(path: RunRetention.indexFileName), atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(atPath: directory.url.appending(path: "accepted").path(percentEncoded: false), withDestinationPath: index[0])
    try FileManager.default.createSymbolicLink(atPath: directory.url.appending(path: "accepted-dark").path(percentEncoded: false), withDestinationPath: index[1])

    let selection = try RunRetention.prune(appDirectory: directory.url, keep: 1)

    #expect(selection.deleted == [index[2]])
    #expect(directory.exists(index[0]) && directory.exists(index[1]))
  }

  @Test func shouldCountTheFlowsRelaunchedForBareTabs() {
    var relaunched = Sample.flow("a")
    relaunched.notes = ["Relaunched once at step 1: the tab bar came up without its identifiers (F-launch-tab-ids)."]
    let report = Sample.report(devices: [Sample.device(.phone, flows: [relaunched, Sample.flow("b")]), Sample.device(.mac, flows: [relaunched])])
    #expect(report.tabIdentifierRelaunches == 2)
    #expect(ReportRenderer(report: report).render().contains("2 flows (F-launch-tab-ids)"))
  }

  @Test func shouldReadTheiPadAndTheRunsVariantFromItsInfo() throws {
    let info = try RunInfo.parse("app=Accrue\nrunID=20261126-101500-f042187\ndevices=mac,pad,phone\nappearance=dark\ncontentSize=\n")
    #expect(info.devices.sorted() == [.phone, .pad, .mac])
    #expect(info.appearance == "dark" && info.contentSize == nil)
    #expect(DeviceKind.pad.displayName == "iPad")
  }
}
