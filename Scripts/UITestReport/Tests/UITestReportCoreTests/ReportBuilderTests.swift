import Foundation
import Testing

@testable import UITestReportCore

/// Stands in for xcresulttool: a bundle is a folder holding `tests.json` and an `attachments/` folder copied out on export.
private struct FolderResultBundleTool: ResultBundleTool {
  func testResults(bundle: URL) throws(ReportError) -> Data {
    guard let data = try? Data(contentsOf: bundle.appending(path: "tests.json")) else { throw .toolFailed(tool: "fake", status: 1, output: "no tests.json") }
    return data
  }

  func exportAttachments(bundle: URL, to directory: URL) throws(ReportError) {
    let source = bundle.appending(path: "attachments")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: source.path(percentEncoded: false)) else { return }
    for name in names { try? FileManager.default.copyItem(at: source.appending(path: name), to: directory.appending(path: name)) }
  }
}

@Suite("ReportBuilder", TestTimeLimit.standard)
struct ReportBuilderTests {
  private let firstID = "20261126-101500-f042187"
  private let secondID = "20261126-111500-f042187"

  private func makeRun(_ id: String, in root: TemporaryDirectory, shot: RGBAImage?, devices: String = "phone,mac", extra: String = "", passing: Bool = false) throws -> URL {
    let run = root.url.appending(path: id, directoryHint: .isDirectory)
    var info = "app=Memoir\nrunID=\(id)\nsha=f042187aaaa\ndirty=false\ndevices=\(devices)\nphone.state=finished\nphone.exit=65\n"
    info += "startedAt=2026-11-26T10:15:00Z\nendedAt=2026-11-26T10:20:00Z\n" + extra
    try root.write(Data(info.utf8), to: "\(id)/\(RunInfo.fileName)")
    try root.write(Data("bplist".utf8), to: "\(id)/result-phone.xcresult/Info.plist")
    var results = try Fixture.data("test-results.json")
    if passing { results = Data(String(decoding: results, as: UTF8.self).replacingOccurrences(of: #""result" : "Failed""#, with: #""result" : "Passed""#).utf8) }
    try root.write(results, to: "\(id)/result-phone.xcresult/tests.json")
    let attachments = "\(id)/result-phone.xcresult/attachments"
    try root.write(Fixture.data("attachments-manifest.json"), to: "\(attachments)/manifest.json")
    try root.write(Fixture.data("flow-manifest.json"), to: "\(attachments)/AAAAAAAA-0000-0000-0000-000000000003.json")
    try root.write(Data("mp4".utf8), to: "\(attachments)/AAAAAAAA-0000-0000-0000-000000000001.mp4")
    if let shot { _ = try Pixels.png(shot, in: root, at: "\(attachments)/AAAAAAAA-0000-0000-0000-000000000002.png") }
    return run
  }

  @Test func shouldBuildTheFirstRunAsTheAcceptedOne() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: Pixels.image(width: 20, height: 20, fill: (255, 255, 255)))
    try FileManager.default.createSymbolicLink(atPath: root.url.appending(path: "accepted").path(percentEncoded: false), withDestinationPath: firstID)

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool()).build()

    #expect(report.comparison == .isBaseline)
    #expect(report.device(.phone)?.status == .completed)
    #expect(report.device(.phone)?.counts == OutcomeCounts(passed: 1, failed: 1, skipped: 1))
    #expect(report.device(.mac)?.status == .notStarted(reason: nil))
    #expect(root.exists("\(firstID)/index.html"))
    #expect(root.exists("\(firstID)/manifest.json"))
    #expect(root.exists("\(firstID)/shots/phone/memoir.onboarding.money-only/01-choose-money.png"))
    #expect(root.exists("\(firstID)/video/phone/memoir.onboarding.money-only.mp4"))
    #expect(!root.exists("\(firstID)/.attachments"))
    #expect(try RunReport.decode(Data(contentsOf: run.appending(path: RunReport.fileName))) == report)
  }

  @Test func shouldCompareWithTheAcceptedRunAndSurviveARebuild() throws {
    let root = try TemporaryDirectory()
    let first = try makeRun(firstID, in: root, shot: Pixels.image(width: 20, height: 20, fill: (255, 255, 255)), devices: "phone", passing: true)
    try ReportBuilder(runDirectory: first, tool: FolderResultBundleTool()).build()
    try FileManager.default.createSymbolicLink(atPath: root.url.appending(path: "accepted").path(percentEncoded: false), withDestinationPath: firstID)
    let second = try makeRun(secondID, in: root, shot: Pixels.image(width: 20, height: 20, fill: (255, 255, 255), block: (10, (0, 0, 0))))

    let report = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool()).build()
    let rebuilt = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool()).build()

    guard case .against(let comparison) = report.comparison else {
      Issue.record("expected a comparison, got \(report.comparison)")
      return
    }
    #expect(comparison.runID == firstID)
    #expect(comparison.uncomparedDevices == [.mac])
    let step = try #require(comparison.changes.first?.steps.first)
    #expect(step.deltas == [.screenshot(.changed(fraction: 0.25))])
    #expect(root.exists("\(secondID)/\(try #require(step.diffImage))"))
    #expect(root.exists("\(secondID)/\(try #require(step.baselineScreenshot))"))
    #expect(rebuilt == report)
    #expect(report.device(.phone)?.flows.allSatisfy { $0.outcome != .unknown } == true)
  }

  @Test(arguments: [("flows=memoir.smoke\n", true, "it ran only memoir.smoke"), ("", false, "flow(s) failed")])
  func shouldNotCompareWithAnAcceptedRunThatIsNotAWholePassingRun(extra: String, passing: Bool, shortfall: String) throws {
    let root = try TemporaryDirectory()
    let first = try makeRun(firstID, in: root, shot: nil, devices: "phone", extra: extra, passing: passing)
    try ReportBuilder(runDirectory: first, tool: FolderResultBundleTool()).build()
    try FileManager.default.createSymbolicLink(atPath: root.url.appending(path: "accepted").path(percentEncoded: false), withDestinationPath: firstID)
    let second = try makeRun(secondID, in: root, shot: nil, devices: "phone", passing: true)

    let report = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool()).build()
    let explicit = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool(), against: firstID).build()

    guard case .none(let reason) = report.comparison else {
      Issue.record("expected no comparison, got \(report.comparison)")
      return
    }
    #expect(reason.hasPrefix("the accepted run \(firstID) is not a whole run that passed") && reason.contains(shortfall))
    #expect(explicit.comparison.baselineRunID == firstID)
  }

  @Test func shouldCompareWithAnExplicitRun() throws {
    let root = try TemporaryDirectory()
    let first = try makeRun(firstID, in: root, shot: nil)
    try ReportBuilder(runDirectory: first, tool: FolderResultBundleTool()).build()
    let second = try makeRun(secondID, in: root, shot: nil)

    let report = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool(), against: firstID).build()

    #expect(report.comparison.baselineRunID == firstID)
  }

  @Test func shouldBuildAReportWithoutAResultBundle() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil, extra: "mac.state=timed-out\n")
    try FileManager.default.removeItem(at: run.appending(path: "result-phone.xcresult"))

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool()).build()

    #expect(report.device(.phone)?.status == .noResults(reason: "no result bundle"))
    #expect(report.device(.phone)?.exitCode == 65)
    #expect(report.device(.mac)?.status == .timedOut)
    #expect(report.comparison == .none(reason: "no accepted run"))
    #expect(root.exists("\(firstID)/index.html"))
  }

  @Test func shouldReportABundleWithNoTestsAsNoResults() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil, devices: "phone")
    try root.write(Data(#"{"testNodes":[]}"#.utf8), to: "\(firstID)/result-phone.xcresult/tests.json")
    try FileManager.default.removeItem(at: run.appending(path: "result-phone.xcresult/attachments"))

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool()).build()

    guard case .noResults(let reason) = report.device(.phone)?.status else {
      Issue.record("expected no results")
      return
    }
    #expect(reason.contains("build may have failed"))
  }

  @Test func shouldNotCompareWithARunMissingItsManifest() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(secondID, in: root, shot: nil, devices: "phone")
    try root.write(Data(), to: "\(firstID)/run-info.txt")

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool(), against: firstID).build()

    #expect(report.comparison == .none(reason: "run \(firstID) has no manifest.json"))
  }

  @Test func shouldRefuseARunFolderWhoseInfoNamesAnotherRun() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil)
    try root.write(Data("app=Memoir\nrunID=\(secondID)\n".utf8), to: "\(firstID)/\(RunInfo.fileName)")

    #expect(throws: ReportError.unreadableRunInfo("run id \(secondID) does not match its folder \(firstID)")) {
      try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool()).build()
    }
  }

  private func accepted(in root: TemporaryDirectory) -> String? {
    try? FileManager.default.destinationOfSymbolicLink(atPath: root.url.appending(path: "accepted").path(percentEncoded: false))
  }

  @Test func shouldMakeTheFirstWholePassingRunTheAcceptedOne() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil, devices: "phone", passing: true)

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool(), acceptsFirstRun: true).build()

    #expect(accepted(in: root) == firstID)
    #expect(report.comparison == .isBaseline)
  }

  @Test(arguments: [
    ("setupFailure=mise run bootstrap failed\n", "phone", true), ("interrupted=true\n", "phone", true), ("phone.state=interrupted\n", "phone", true), ("", "mac", true),
    ("flows=memoir.smoke\n", "phone", true), ("", "phone,mac", true), ("", "phone", false),
  ])
  func shouldNeverMakeAPartialOrFailingRunTheFirstAcceptedOne(extra: String, devices: String, passing: Bool) throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil, devices: devices, extra: extra, passing: passing)

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool(), acceptsFirstRun: true).build()

    #expect(accepted(in: root) == nil)
    #expect(report.comparison == .none(reason: "no accepted run"))
  }

  @Test func shouldLeaveAnExistingAcceptedRunAlone() throws {
    let root = try TemporaryDirectory()
    let first = try makeRun(firstID, in: root, shot: nil, devices: "phone", passing: true)
    try ReportBuilder(runDirectory: first, tool: FolderResultBundleTool(), acceptsFirstRun: true).build()
    let second = try makeRun(secondID, in: root, shot: nil, devices: "phone", passing: true)

    let report = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool(), acceptsFirstRun: true).build()

    #expect(accepted(in: root) == firstID)
    #expect(report.comparison.baselineRunID == firstID)
  }

  @Test func shouldKeepAVariantRunsBaselineApartFromTheDefaultOne() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil, devices: "phone", extra: "appearance=dark\ncontentSize=accessibility-extra-extra-extra-large\n", passing: true)

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool(), acceptsFirstRun: true, acceptedLinkName: "accepted-dark").build()

    #expect(accepted(in: root) == nil)
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: root.url.appending(path: "accepted-dark").path(percentEncoded: false))) == firstID)
    #expect(report.appearance == "dark" && report.contentSize == "accessibility-extra-extra-extra-large")
    #expect(ReportRenderer(report: report).render().contains("accessibility-extra-extra-extra-large"))
  }

  @Test(arguments: [("accepted", true), ("accepted-dark", true), ("accepted-dark-axxxl", true), ("accepted-", false), ("accepted-Dark", false), ("../accepted", false)])
  func shouldNameAcceptedLinksSafely(name: String, isValid: Bool) {
    #expect(ReportBuilder.isValidAcceptedLink(name) == isValid)
  }

  @Test func shouldAcceptNothingUnlessAsked() throws {
    let root = try TemporaryDirectory()
    let run = try makeRun(firstID, in: root, shot: nil)

    try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool()).build()

    #expect(accepted(in: root) == nil)
  }

  @Test func shouldReadAManifestWrittenBeforeInterruptedAndFlowSetsExisted() throws {
    let comparison = BaselineComparison(runID: firstID, changes: [], uncomparedDevices: [.mac], flowSets: .complete)
    let report = Sample.report(runID: secondID, devices: [Sample.device(.phone, flows: [Sample.flow("a")])], comparison: .against(comparison))
    var json = try #require(try JSONSerialization.jsonObject(with: report.jsonData()) as? [String: Any])
    json["interrupted"] = nil
    var against = try #require((json["comparison"] as? [String: Any])?["against"] as? [String: Any])
    var inner = try #require(against["_0"] as? [String: Any])
    inner["flowSets"] = nil
    inner["comparesFlowSets"] = false
    against["_0"] = inner
    json["comparison"] = ["against": against]

    let decoded = try RunReport.decode(JSONSerialization.data(withJSONObject: json))

    #expect(!decoded.interrupted)
    guard case .against(let old) = decoded.comparison else {
      Issue.record("expected a comparison")
      return
    }
    #expect(old.flowSets == FlowSetComparison(addedFlows: false, removedFlows: false))
    #expect(old.uncomparedDevices == [.mac])
  }

  @Test func shouldRebuildABaselineOfAnOlderSchemaBeforeComparing() throws {
    let root = try TemporaryDirectory()
    let first = try makeRun(firstID, in: root, shot: nil, devices: "phone", passing: true)
    try ReportBuilder(runDirectory: first, tool: FolderResultBundleTool(), acceptsFirstRun: true).build()
    try root.write(Data(#"{"schemaVersion":0}"#.utf8), to: "\(firstID)/\(RunReport.fileName)")
    let second = try makeRun(secondID, in: root, shot: nil)

    let report = try ReportBuilder(runDirectory: second, tool: FolderResultBundleTool()).build()

    #expect(report.comparison.baselineRunID == firstID)
    let rebuilt = try RunReport.decode(Data(contentsOf: first.appending(path: RunReport.fileName)))
    #expect(rebuilt.comparison == .isBaseline)
    #expect(accepted(in: root) == firstID)
  }

  @Test func shouldExplainABaselineThatCanNeitherBeReadNorRebuilt() throws {
    let root = try TemporaryDirectory()
    try root.write(Data(#"{"schemaVersion":0}"#.utf8), to: "\(firstID)/\(RunReport.fileName)")
    let run = try makeRun(secondID, in: root, shot: nil)

    let report = try ReportBuilder(runDirectory: run, tool: FolderResultBundleTool(), against: firstID).build()

    guard case .none(let reason) = report.comparison else {
      Issue.record("expected no comparison, got \(report.comparison)")
      return
    }
    #expect(reason.contains("rebuilding it failed"))
  }
}
