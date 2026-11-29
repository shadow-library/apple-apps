import Foundation
import Testing

@testable import UITestReportCore

@Suite("Report inputs", TestTimeLimit.quick)
struct InputsTests {
  @Test func shouldDecodeAFlowManifestWithStepsThatNeverStarted() throws {
    let manifest = try Fixture.flowManifest()

    #expect(manifest.flowID == "memoir.onboarding.money-only")
    #expect(manifest.device.kind == .phone)
    #expect(manifest.steps.map(\.outcome) == [.passed, .failed, .skipped])
    #expect(manifest.steps[2].startedAt == nil)
    #expect(manifest.steps[2].offsetStart == nil)
    #expect(manifest.steps[1].failure == FlowManifestRecord.Failure(message: "XCTAssertTrue failed - the limit field is missing", file: "OnboardingFlows.swift", line: 12))
    #expect(manifest.steps[1].audit.map(\.kind) == ["audit-unavailable"])
    #expect(manifest.steps[0].startedAt == Date(timeIntervalSince1970: 1_795_673_701))
  }

  @Test func shouldReadNotesFromAFlowManifestAndDefaultToNone() throws {
    #expect(try Fixture.flowManifest().notes.isEmpty)
    var json = try #require(String(data: Fixture.data("flow-manifest.json"), encoding: .utf8))
    json = json.replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":1,\"notes\":[\"Relaunched once.\"]")

    #expect(try FlowManifestRecord.decode(Data(json.utf8)).notes == ["Relaunched once."])
  }

  @Test func shouldRefuseAFlowManifestOfAnotherSchemaVersion() throws {
    var json = try #require(String(data: Fixture.data("flow-manifest.json"), encoding: .utf8))
    json = json.replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":2")

    #expect(throws: ReportError.unsupportedFlowManifestVersion(2)) { try FlowManifestRecord.decode(Data(json.utf8)) }
  }

  @Test func shouldRefuseAFlowManifestThatIsNotJSON() {
    #expect {
      try FlowManifestRecord.decode(Data("nope".utf8))
    } throws: { error in
      guard case ReportError.unreadableFlowManifest = error else { return false }
      return true
    }
  }

  @Test func shouldReadTestCasesWithTheirFailuresAndSkipMessages() throws {
    let results = try TestResultsDocument.decode(Fixture.data("test-results.json"))
    let cases = results.testCases

    #expect(cases.map(\.identifier) == ["OnboardingFlows/testShouldOnboardForMoneyOnly()", "OnboardingFlows/testShouldOnboardForEverything()", "LegacyTests/testShouldSkip()"])
    #expect(cases.map(\.outcome) == [.failed, .passed, .skipped])
    #expect(cases[0].failures == [FailureReport(message: "XCTAssertTrue failed - the limit field is missing", file: "OnboardingFlows.swift", line: 12)])
    #expect(cases[1].failures.isEmpty)
    #expect(cases[2].skipMessage == "Test skipped - not a regression test")
    #expect(results.devices?.first?.modelName == "iPhone 17")
  }

  @Test func shouldKeepOnlyTheFileNameOfAFailureLocation() {
    let node = TestResultsDocument.Node(
      name: "Boom", nodeType: "Failure Message", nodeIdentifier: nil, result: nil, durationInSeconds: nil, details: nil,
      sourceLocation: TestResultsDocument.SourceLocation(filePath: "/Users/someone/Apps/Memoir/UITests/Flows.swift", lineNumber: 7), children: nil)

    #expect(TestCaseResult.failure(node) == FailureReport(message: "Boom", file: "Flows.swift", line: 7))
    #expect(
      TestCaseResult.failure(.init(name: "plain words: with a colon", nodeType: "Failure Message")) == FailureReport(message: "plain words: with a colon", file: nil, line: nil))
  }

  @Test func shouldJoinIdentifiersWithAndWithoutParentheses() {
    #expect(TestIdentifier.normalized("Suite/testShould()") == TestIdentifier.normalized("Suite/testShould"))
  }

  @Test func shouldStripXcresulttoolsCounterAndUUIDFromAttachmentNames() {
    let image = AttachmentManifestEntry.Attachment(
      exportedFileName: "X.png", suggestedHumanReadableName: "memoir.onboarding.money-only_01-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", timestamp: nil)
    let manifest = AttachmentManifestEntry.Attachment(
      exportedFileName: "Y.json", suggestedHumanReadableName: "flow-manifest.json_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.json", timestamp: nil)
    let video = AttachmentManifestEntry.Attachment(exportedFileName: "Z.mp4", suggestedHumanReadableName: "Screen Recording 2026-11-26 at 10.15.00.mp4", timestamp: 1)

    #expect(image.baseName == "memoir.onboarding.money-only_01-choose-money")
    #expect(image.kind == .image)
    #expect(manifest.kind == .flowManifest)
    #expect(video.kind == .video)
    #expect(video.instant == Date(timeIntervalSince1970: 1))
  }

  @Test(arguments: [
    ("memoir.onboarding.money-only/01-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", true),
    ("memoir.onboarding.money-only_01-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", true),
    ("memoir.onboarding.money-only/01-choose-money.png_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", true),
    ("memoir.onboarding.money-only01-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", true),
    ("memoir.onboarding.money-only-01-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", true),
    ("01-choose-money.png", false),
    ("memoir.onboarding.money-only101-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", false),
    ("other.flow01-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", false),
    ("memoir.onboarding.money-only/101-choose-money_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", false),
    ("memoir.onboarding.money-only/01-choose-money-twice_0_5D1D1A43-1B6E-4C35-9F0E-0D4C2C2E7A11.png", false),
  ])
  func shouldMatchAScreenshotByItsStepNameHoweverTheFolderIsWritten(name: String, matches: Bool) {
    let attachment = AttachmentManifestEntry.Attachment(exportedFileName: "X.png", suggestedHumanReadableName: name, timestamp: nil)

    #expect(attachment.isScreenshot(named: "memoir.onboarding.money-only/01-choose-money.png") == matches)
  }

  @Test func shouldParseRunInfoWithLaterLinesWinning() throws {
    let text = """
      app=Memoir
      runID=20261126-101500-f042187
      sha=f042187abc
      dirty=true
      startedAt=2026-11-26T10:15:00Z
      flows=memoir.onboarding.money-only, money
      devices=phone,mac
      phone.state=running
      phone.state=finished
      phone.exit=65
      mac.state=timed-out
      endedAt=2026-11-26T10:45:00Z
      interrupted=true
      """
    let info = try RunInfo.parse(text)

    #expect(info.isDirty)
    #expect(info.flowsFilter == ["memoir.onboarding.money-only", "money"])
    #expect(info.devices == [.phone, .mac])
    #expect(info.deviceStates[.phone] == .finished(exitCode: 65))
    #expect(info.deviceStates[.mac] == .timedOut)
    #expect(info.endedAt == Date(timeIntervalSince1970: 1_795_689_900))
    #expect(info.interrupted)
  }

  @Test func shouldTreatADeviceTheScriptNeverReachedAsNotStarted() throws {
    let info = try RunInfo.parse("app=Memoir\nrunID=20261126-101500-f042187\ndevices=phone,mac\nphone.state=finished\nphone.exit=0\n")

    #expect(info.deviceStates[.mac] == .notStarted(reason: nil))
    #expect(!info.interrupted)
  }

  @Test func shouldRefuseRunInfoWithoutAValidRunID() {
    #expect(throws: ReportError.unreadableRunInfo("no valid runID")) { try RunInfo.parse("app=Memoir\nrunID=../../etc\n") }
  }

  @Test(arguments: [
    ("20261126-101500-f042187", true), ("20261126-101500-F042187", false), ("20261126-101500-f04218", false), ("latest", false), ("../20261126-101500-f042187", false),
    ("20261126-1015000-f042187", false),
  ])
  func shouldAcceptOnlyRunIDsTheRunnerCreates(id: String, valid: Bool) {
    #expect(RunID.isValid(id) == valid)
  }
}

extension TestResultsDocument.Node {
  init(name: String, nodeType: String) {
    self.init(name: name, nodeType: nodeType, nodeIdentifier: nil, result: nil, durationInSeconds: nil, details: nil, sourceLocation: nil, children: nil)
  }
}
