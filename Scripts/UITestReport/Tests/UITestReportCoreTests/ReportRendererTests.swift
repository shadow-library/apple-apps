import Foundation
import Testing

@testable import UITestReportCore

@Suite("ReportRenderer", TestTimeLimit.quick)
struct ReportRendererTests {
  private func render(_ report: RunReport) -> String { ReportRenderer(report: report).render() }

  private func against(_ changes: [FlowChange], uncompared: [DeviceKind] = [], flowSets: FlowSetComparison = .complete) -> Comparison {
    .against(BaselineComparison(runID: "20261125-090000-a857a27", changes: changes, uncomparedDevices: uncompared, flowSets: flowSets))
  }

  @Test func shouldRenderAFailedStepWithoutAScreenshot() {
    var step = Sample.step(2, "Enter the limit", outcome: .failed)
    step.failure = FailureReport(message: "the limit field is <missing>", file: "OnboardingFlows.swift", line: 12)
    step.missingIdentifiers = ["Button “Done”"]
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [Sample.flow("a", outcome: .failed, steps: [step])])]))

    #expect(html.contains("No screenshot."))
    #expect(html.contains("the limit field is &lt;missing&gt;"))
    #expect(html.contains("<code>OnboardingFlows.swift:12</code>"))
    #expect(html.contains("Missing identifiers:"))
    #expect(html.contains("Button “Done”"))
    #expect(!html.contains("<missing>"))
  }

  @Test func shouldRenderAFlowsNotesWithoutChangingItsOutcome() {
    var flow = Sample.flow("a", outcome: .passed, steps: [])
    flow.notes = ["Relaunched once: <tab bar>"]
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [flow])]))

    #expect(html.contains("<li>Relaunched once: &lt;tab bar&gt;</li>"))
    #expect(html.contains("<span class=\"badge pass\">passed</span>"))
  }

  @Test func shouldRenderASkippedFlowWithoutAManifest() {
    var flow = FlowReport(key: "test:LegacyTests/testShouldSkip", flowID: nil, title: "testShouldSkip()", testIdentifier: "LegacyTests/testShouldSkip()", outcome: .skipped)
    flow.skipMessage = "Test skipped - not a regression test"
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [flow])]))

    #expect(html.contains("No flow manifest: only the test's outcome is known."))
    #expect(html.contains("<span class=\"badge skip\">skipped</span>"))
    #expect(html.contains("Test skipped - not a regression test"))
    #expect(html.contains("0 passed</span> · <span class=\"fail-text\">0 failed</span> · <span class=\"muted\">1 skipped"))
  }

  @Test func shouldOfferNoPlaybackWithoutAVideo() {
    var step = Sample.step(1, "Open", screenshot: "shots/phone/a/01-open.png")
    step.seek = VideoSeek(video: 0, seconds: 3)
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [Sample.flow("a", steps: [step])])]))

    #expect(html.contains("No video."))
    #expect(!html.contains("<video"))
    #expect(!html.contains("Play from this step"))
    #expect(html.contains("src=\"shots/phone/a/01-open.png\""))
  }

  @Test func shouldLinkEachStepIntoTheVideo() {
    var step = Sample.step(1, "Open")
    step.seek = VideoSeek(video: 0, seconds: 72.25)
    let flow = Sample.flow("memoir.a", steps: [step], videos: [VideoReport(path: "video/phone/memoir.a.mp4", startedAt: nil)])
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [flow])]))

    #expect(html.contains("<video id=\"video-phone-memoir-a-0\" controls preload=\"metadata\" src=\"video/phone/memoir.a.mp4\"></video>"))
    #expect(html.contains("href=\"video/phone/memoir.a.mp4#t=72.2\" data-video=\"video-phone-memoir-a-0\" data-t=\"72.2\">Play from this step (1:12)</a>"))
  }

  @Test func shouldShowAMacOnlyFlowBesideAnEmptyPhoneColumn() {
    let report = Sample.report(devices: [
      Sample.device(.phone, flows: [Sample.flow("shared")]), Sample.device(.mac, flows: [Sample.flow("shared"), Sample.flow("settings-window")]),
    ])
    let html = render(report)

    #expect(html.contains("id=\"flow-settings-window\""))
    #expect(html.components(separatedBy: "Not run on iPhone.").count == 2)
    #expect(!html.contains("Not run on Mac."))
  }

  @Test func shouldSayADeviceWithoutResultsGaveNoneRatherThanSkippingTheFlow() {
    let report = Sample.report(devices: [Sample.device(.phone, flows: [Sample.flow("a")]), Sample.device(.mac, status: .timedOut, flows: [])])
    let html = render(report)

    #expect(html.contains("No results from Mac in this run."))
    #expect(!html.contains("Not run on Mac."))
  }

  @Test func shouldOpenOnChangesOnlyWhenTheAcceptedRunDiffers() {
    let changed = Sample.report(devices: [], comparison: against([FlowChange(device: .phone, key: "new", title: "New", delta: .added)]))
    let unchanged = Sample.report(devices: [], comparison: against([]))

    #expect(ReportRenderer(report: changed).defaultView == .changes)
    #expect(ReportRenderer(report: unchanged).defaultView == .all)
    #expect(ReportRenderer(report: Sample.report(devices: [], comparison: .isBaseline)).defaultView == .all)
    #expect(render(changed).contains("data-default-view=\"changes\""))
  }

  @Test func shouldSayNothingChanged() {
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [Sample.flow("a")])], comparison: against([])))

    #expect(html.contains("Nothing changed since 20261125-090000-a857a27."))
  }

  @Test func shouldSayWhenThisRunIsTheAcceptedOne() {
    #expect(render(Sample.report(devices: [], comparison: .isBaseline)).contains("This run is the accepted run"))
  }

  @Test func shouldShowAFlowTheAcceptedRunLackedAsNew() {
    let html = render(
      Sample.report(
        devices: [Sample.device(.phone, flows: [Sample.flow("new")])], comparison: against([FlowChange(device: .phone, key: "new", title: "Flow new", delta: .added)])))

    #expect(html.contains("iPhone · Flow new <span class=\"badge info\">new flow</span>"))
    #expect(html.contains("<a href=\"#flow-new\">in all results</a>"))
  }

  @Test func shouldShowAcceptedCurrentAndDiffSideBySide() {
    let step = StepChange(
      index: 1, title: "Open", expected: "It opens.", deltas: [.screenshot(.changed(fraction: 0.0123))], screenshot: "shots/phone/a/01-open.png",
      baselineScreenshot: "baseline/phone/a/01-open.png", diffImage: "diff/phone/a/01-open.png")
    let html = render(Sample.report(devices: [], comparison: against([FlowChange(device: .phone, key: "a", title: "A", delta: .changed, steps: [step])])))

    #expect(html.contains("screenshot changed (1.23% of pixels)"))
    #expect(html.contains("<figcaption>Accepted</figcaption>"))
    #expect(html.contains("<figcaption>Current</figcaption>"))
    #expect(html.contains("<figcaption>Difference (red)</figcaption>"))
    #expect(html.contains("<p class=\"expected\">It opens.</p>"))
  }

  @Test func shouldNoteDevicesLeftUncomparedAndAFlowFilter() {
    let html = render(Sample.report(devices: [], comparison: against([], uncompared: [.mac], flowSets: FlowSetComparison(addedFlows: true, removedFlows: false))))

    #expect(html.contains("Mac was not compared"))
    #expect(html.contains("This run used a flow filter"))
    #expect(!html.contains("The accepted run used a flow filter"))
  }

  @Test func shouldKeyManualChecksByRunAndStep() {
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [Sample.flow("a", steps: [Sample.step(1, "Open")])])]))

    #expect(html.contains("data-review-store=\"uitest-review:Memoir:20261126-101500-f042187\""))
    #expect(html.contains("data-review-key=\"phone/a/1-Open\""))
    #expect(html.contains("id=\"copy-review\""))
  }

  @Test func shouldEscapeEveryTextFromTheRun() {
    var flow = Sample.flow("a\"><script>", steps: [Sample.step(1, "<b>Bold</b>")])
    flow.title = "Title & <i>more</i>"
    let html = render(Sample.report(devices: [Sample.device(.phone, flows: [flow])]))

    #expect(!html.contains("<b>Bold</b>"))
    #expect(!html.contains("a\"><script>"))
    #expect(html.contains("Title &amp; &lt;i&gt;more&lt;/i&gt;"))
    #expect(html.components(separatedBy: "<script>").count == 2)
  }

  @Test func shouldShowEachDevicesStatusInTheHeader() {
    let report = Sample.report(devices: [
      Sample.device(.phone, status: .noResults(reason: "no result bundle"), flows: []), Sample.device(.mac, status: .notStarted(reason: "the phone run stopped"), flows: []),
    ])
    let html = render(report)

    #expect(html.contains("<span class=\"badge fail\">no results</span> <span class=\"muted\">no result bundle</span>"))
    #expect(html.contains("<span class=\"badge skip\">not run</span>"))
    #expect(html.contains("No tests reported results in this run."))
  }

  @Test func shouldPercentEncodePathsInLinks() {
    #expect(HTML.href("shots/phone/a b/01#x.png") == "shots/phone/a%20b/01%23x.png")
    #expect(HTML.href("video/phone/a.mp4", fragment: "t=1.0") == "video/phone/a.mp4#t=1.0")
  }

  @Test func shouldSayTheRunWasInterrupted() {
    var report = Sample.report(devices: [])
    report.interrupted = true

    #expect(render(report).contains("The run was interrupted before it finished."))
    #expect(!render(Sample.report(devices: [])).contains("interrupted before"))
  }
}
