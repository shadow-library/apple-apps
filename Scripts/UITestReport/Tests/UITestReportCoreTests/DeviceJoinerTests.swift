import Foundation
import Testing

@testable import UITestReportCore

@Suite("DeviceJoiner", TestTimeLimit.quick)
struct DeviceJoinerTests {
  private func export(kind: DeviceKind = .phone, manifests: [String: FlowManifestRecord]? = nil) throws -> DeviceExport {
    let results = try TestResultsDocument.decode(Fixture.data("test-results.json"))
    let attachments = try AttachmentManifestEntry.decode(Fixture.data("attachments-manifest.json"))
    let flowManifests = try manifests ?? ["OnboardingFlows/testShouldOnboardForMoneyOnly()": Fixture.flowManifest()]
    return DeviceExport(
      kind: kind, tests: results.testCases, attachments: attachments, manifests: flowManifests, bundleDevice: results.devices?.first, withholdsVideo: kind == .mac)
  }

  @Test func shouldJoinAFlowManifestWithItsOutcomeScreenshotsAndVideo() throws {
    let joined = DeviceJoiner.join(try export())
    let flow = try #require(joined.flows.first { $0.key == "memoir.onboarding.money-only" })

    #expect(flow.outcome == .failed)
    #expect(flow.durationSeconds == 42.5)
    #expect(flow.steps.map(\.screenshot) == ["shots/phone/memoir.onboarding.money-only/01-choose-money.png", nil, nil])
    #expect(flow.videos == [VideoReport(path: "video/phone/memoir.onboarding.money-only.mp4", startedAt: Date(timeIntervalSince1970: 1_795_673_700))])
    #expect(flow.steps[0].seek == VideoSeek(video: 0, seconds: 1))
    #expect(flow.steps[1].seek == VideoSeek(video: 0, seconds: 5))
    #expect(flow.steps[2].seek == nil)
    #expect(flow.failures.isEmpty)
    #expect(
      joined.copies == [
        FileCopy(source: "AAAAAAAA-0000-0000-0000-000000000001.mp4", destination: "video/phone/memoir.onboarding.money-only.mp4"),
        FileCopy(source: "AAAAAAAA-0000-0000-0000-000000000002.png", destination: "shots/phone/memoir.onboarding.money-only/01-choose-money.png"),
      ])
    #expect(joined.model == "iPhone 17")
    #expect(joined.os == "iOS 27.2")
  }

  @Test func shouldKeepTestsWithoutAFlowManifestFromTheirOutcomes() throws {
    let joined = DeviceJoiner.join(try export())

    #expect(joined.flows.map(\.key) == ["memoir.onboarding.money-only", "test:OnboardingFlows/testShouldOnboardForEverything", "test:LegacyTests/testShouldSkip"])
    let skipped = try #require(joined.flows.last)
    #expect(!skipped.hasManifest)
    #expect(skipped.outcome == .skipped)
    #expect(skipped.skipMessage == "Test skipped - not a regression test")
  }

  @Test func shouldShowTheXcresultFailuresOfATestWithoutAManifest() throws {
    let joined = DeviceJoiner.join(try export(manifests: [:]))
    let flow = try #require(joined.flows.first)

    #expect(flow.key == "test:OnboardingFlows/testShouldOnboardForMoneyOnly")
    #expect(flow.failures == [FailureReport(message: "XCTAssertTrue failed - the limit field is missing", file: "OnboardingFlows.swift", line: 12)])
    #expect(joined.os == "iOS 27.2")
  }

  @Test func shouldWithholdMacRecordingsButKeepTheirScreenshots() throws {
    let joined = DeviceJoiner.join(try export(kind: .mac))
    let flow = try #require(joined.flows.first)

    #expect(flow.videos.isEmpty)
    #expect(flow.steps.allSatisfy { $0.seek == nil })
    #expect(joined.withheldVideos == 1)
    #expect(flow.steps[0].screenshot == "shots/mac/memoir.onboarding.money-only/01-choose-money.png")
    #expect(joined.warnings.contains { $0.contains("reports a phone device in the mac bundle") })
  }

  @Test func shouldKeepAFlowWhoseTestHasNoResult() throws {
    let manifest = try Fixture.flowManifest()
    let joined = DeviceJoiner.join(DeviceExport(kind: .phone, tests: [], attachments: [], manifests: ["OnboardingFlows/testShouldOnboardForMoneyOnly()": manifest]))
    let flow = try #require(joined.flows.first)

    #expect(flow.outcome == .failed)
    #expect(flow.durationSeconds == 42)
    #expect(flow.steps[0].screenshot == nil)
    #expect(joined.warnings.count == 2)
  }

  @Test func shouldGiveAFlowIDUsedTwiceADistinctKey() throws {
    let manifest = try Fixture.flowManifest()
    var second = manifest
    second.testIdentifier = "OnboardingFlows/testShouldOnboardForEverything"
    let joined = DeviceJoiner.join(
      DeviceExport(
        kind: .phone,
        tests: [
          TestCaseResult(identifier: "OnboardingFlows/testShouldOnboardForMoneyOnly()", name: "a", outcome: .passed, durationSeconds: 1, failures: []),
          TestCaseResult(identifier: "OnboardingFlows/testShouldOnboardForEverything()", name: "b", outcome: .passed, durationSeconds: 1, failures: []),
        ], attachments: [], manifests: ["a": manifest, "b": second]))

    #expect(joined.flows.map(\.key) == ["memoir.onboarding.money-only", "memoir.onboarding.money-only~2"])
  }

  @Test func shouldKeepFailuresOutsideEveryStepAtTheFlow() throws {
    var manifest = try Fixture.flowManifest()
    manifest.steps = manifest.steps.map { step in
      var step = step
      step.failure = nil
      return step
    }
    let joined = DeviceJoiner.join(try export(manifests: ["x": manifest]))

    #expect(joined.flows[0].failures.count == 1)
  }

  @Test(arguments: [
    ("memoir.onboarding.money-only/01-choose-money.png", "shots/phone/memoir.onboarding.money-only/01-choose-money.png"),
    ("../../etc/01-x.png", "shots/phone/etc/01-x.png"),
    ("flow id/01 step?.png", "shots/phone/flow-id/01-step-.png"),
  ])
  func shouldKeepScreenshotPathsInsideTheRun(name: String, path: String) {
    #expect(DeviceJoiner.screenshotPath(name, device: .phone) == path)
  }
}

@Suite("VideoSeekCalculator", TestTimeLimit.quick)
struct VideoSeekCalculatorTests {
  private let start = Date(timeIntervalSince1970: 1_000)

  @Test func shouldSeekToTheStepsInstantInTheRecording() {
    #expect(VideoSeekCalculator.seek(stepStart: start + 12, stepOffset: 99, flowStart: start, videos: [start]) == VideoSeek(video: 0, seconds: 12))
  }

  @Test func shouldPickTheLastRecordingBegunByTheStep() {
    let seek = VideoSeekCalculator.seek(stepStart: start + 70, stepOffset: nil, flowStart: start, videos: [start, start + 60, start + 120])

    #expect(seek == VideoSeek(video: 1, seconds: 10))
  }

  @Test func shouldNeverSeekBeforeTheRecordingStarts() {
    #expect(VideoSeekCalculator.seek(stepStart: start, stepOffset: nil, flowStart: nil, videos: [start + 0.6]) == VideoSeek(video: 0, seconds: 0))
  }

  @Test func shouldFallBackToTheManifestOffsetMovedByTheRecordingsLead() {
    #expect(VideoSeekCalculator.seek(stepStart: nil, stepOffset: 4.5, flowStart: start + 2, videos: [start]) == VideoSeek(video: 0, seconds: 6.5))
    #expect(VideoSeekCalculator.seek(stepStart: nil, stepOffset: 4.5, flowStart: nil, videos: [nil]) == VideoSeek(video: 0, seconds: 4.5))
    #expect(VideoSeekCalculator.seek(stepStart: start + 3, stepOffset: 4.5, flowStart: nil, videos: [nil]) == VideoSeek(video: 0, seconds: 4.5))
  }

  @Test func shouldNotSeekWithoutAVideoOrAnyTiming() {
    #expect(VideoSeekCalculator.seek(stepStart: start, stepOffset: 1, flowStart: start, videos: []) == nil)
    #expect(VideoSeekCalculator.seek(stepStart: nil, stepOffset: nil, flowStart: start, videos: [start]) == nil)
  }

  @Test func shouldJoinTheScreenshotOfARealXcresulttoolExport() throws {
    let attachments = try AttachmentManifestEntry.decode(Fixture.data("real-attachments-manifest.json"))
    let manifest = try FlowManifestRecord.decode(Fixture.data("real-flow-manifest.json"))
    let export = DeviceExport(
      kind: .phone, tests: [], attachments: attachments, manifests: ["MemoirSmokeFlows/testShouldLaunch()": manifest], bundleDevice: nil, withholdsVideo: false)

    let joined = DeviceJoiner.join(export)
    let flow = try #require(joined.flows.first { $0.key == "memoir.smoke.launch" })

    #expect(flow.steps.map(\.screenshot) == ["shots/phone/memoir.smoke.launch/01-launch.png"])
    #expect(joined.copies.contains(FileCopy(source: "D507727C-862B-40D7-9118-D08D7996DFBF.png", destination: "shots/phone/memoir.smoke.launch/01-launch.png")))
    #expect(!joined.warnings.contains { $0.contains("screenshot") })
  }
}
