import Foundation

/// Renders the run as one static page: inline style and script, nothing fetched, readable from `file://`.
public struct ReportRenderer: Sendable {
  public let report: RunReport

  public init(report: RunReport) {
    self.report = report
  }

  public enum View: String, Sendable {
    case changes
    case all
  }

  public var defaultView: View {
    guard case .against(let comparison) = report.comparison, !comparison.changes.isEmpty || !comparison.uncomparedDevices.isEmpty else { return .all }
    return .changes
  }

  public func render() -> String {
    let title = "\(report.app) UI tests · \(report.runID)"
    return """
      <!doctype html>
      <html lang="en">
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <meta name="color-scheme" content="light dark">
      <title>\(HTML.escape(title))</title>
      <style>\(ReportAssets.css)</style>
      </head>
      <body data-default-view="\(defaultView.rawValue)" data-review-store="\(HTML.escape("uitest-review:\(report.app):\(report.runID)"))" \
      data-review-title="\(HTML.escape(reviewTitle))">
      <a class="skip-link" href="#main">Skip to results</a>
      \(header())
      <main id="main">
      \(changesSection())
      \(allSection())
      </main>
      <dialog id="review-dialog" aria-labelledby="review-dialog-title">
      <h2 id="review-dialog-title">Review as Markdown</h2>
      <p id="review-dialog-status" role="status"></p>
      <textarea id="review-text" readonly rows="16" aria-labelledby="review-dialog-title"></textarea>
      <form method="dialog"><button>Close</button></form>
      </dialog>
      <script>\(ReportAssets.script)</script>
      </body>
      </html>

      """
  }

  private var reviewTitle: String {
    var parts = ["\(report.app) UI test review — \(report.runID)"]
    if let sha = report.git.sha { parts.append("commit \(sha.prefix(7))\(report.git.dirty ? " (dirty)" : "")") }
    if let baseline = report.comparison.baselineRunID { parts.append("compared with \(baseline)") }
    return parts.joined(separator: ", ")
  }

  private func header() -> String {
    var facts: [(String, String)] = [("Run", HTML.escape(report.runID))]
    let commit = report.git.sha.map { HTML.escape(String($0.prefix(7))) } ?? "unknown"
    facts.append(("Commit", report.git.dirty ? "\(commit) <span class=\"badge warn\">dirty tree</span>" : commit))
    facts.append(("Xcode", HTML.escape(report.xcodeVersion ?? "unknown")))
    facts.append(("macOS", HTML.escape(report.macOSVersion ?? "unknown")))
    facts.append(("Devices", report.devices.map { HTML.escape(deviceName($0)) }.joined(separator: ", ")))
    if let duration = report.duration { facts.append(("Duration", HTML.escape(HTML.duration(duration)))) }
    if let startedAt = report.startedAt { facts.append(("Started", "<time>\(HTML.escape(HTML.instant(startedAt)))</time>")) }
    facts.append(("Sync", HTML.escape(report.sync)))
    if let appearance = report.appearance { facts.append(("Appearance", HTML.escape(appearance))) }
    if let contentSize = report.contentSize { facts.append(("Text size", HTML.escape(contentSize))) }
    if report.tabIdentifierRelaunches > 0 { facts.append(("Tab-id relaunches", "\(report.tabIdentifierRelaunches) flows (F-launch-tab-ids)")) }
    if !report.flowsFilter.isEmpty { facts.append(("Flows", HTML.escape(report.flowsFilter.joined(separator: ", ")))) }
    facts.append(("Compared with", comparisonFact))
    let list = facts.map { "<div><dt>\($0.0)</dt><dd>\($0.1)</dd></div>" }.joined()
    let devices = report.devices.map(deviceCard).joined()
    let changeCount: String
    if case .against(let comparison) = report.comparison { changeCount = " <span class=\"count\">\(comparison.changes.count)</span>" } else { changeCount = "" }
    var setup = report.setupFailure.map { "<p class=\"banner fail\" role=\"alert\">The run stopped before testing: \(HTML.escape($0))</p>" } ?? ""
    if report.interrupted { setup += "<p class=\"banner warn\" role=\"alert\">The run was interrupted before it finished.</p>" }
    return """
      <header class="page">
      <h1>\(HTML.escape(report.app)) UI tests</h1>
      <dl class="facts">\(list)</dl>
      <div class="devices">\(devices)</div>
      \(setup)
      <nav class="views" aria-label="Views">
      <a href="#changes" data-view-link="changes">Changes\(changeCount)</a>
      <a href="#all" data-view-link="all">All results</a>
      <button type="button" id="copy-review">Copy review</button>
      </nav>
      </header>
      """
  }

  private var comparisonFact: String {
    switch report.comparison {
    case .none(let reason): "none (\(HTML.escape(reason)))"
    case .isBaseline: "this run is the accepted run"
    case .against(let comparison): HTML.escape(comparison.runID)
    }
  }

  private func deviceName(_ device: DeviceReport) -> String {
    let name = device.model ?? device.kind.displayName
    guard let os = device.os else { return name }
    return "\(name) (\(os))"
  }

  private func deviceCard(_ device: DeviceReport) -> String {
    let counts = device.counts
    let status: String
    switch device.status {
    case .completed:
      let state = counts.failed > 0 ? "fail" : "pass"
      status = "<span class=\"badge \(state)\">\(counts.failed > 0 ? "failed" : "passed")</span>"
    case .noResults(let reason): status = "<span class=\"badge fail\">no results</span> <span class=\"muted\">\(HTML.escape(reason))</span>"
    case .timedOut: status = "<span class=\"badge fail\">timed out</span>"
    case .interrupted: status = "<span class=\"badge fail\">interrupted</span>"
    case .notStarted(let reason): status = "<span class=\"badge skip\">not run</span> <span class=\"muted\">\(HTML.escape(reason ?? ""))</span>"
    }
    let log = device.log.map { " · <a href=\"\(HTML.href($0))\">log</a>" } ?? ""
    let exit = device.exitCode.map { " · exit \($0)" } ?? ""
    let video = device.videoWithheld ? "<p class=\"muted\">Video withheld: a Mac recording may show the desktop.</p>" : ""
    return """
      <section class="device" aria-label="\(HTML.escape(device.kind.displayName))">
      <h2>\(HTML.escape(deviceName(device)))</h2>
      <p>\(status)</p>
      <p class="tally"><span class="pass-text">\(counts.passed) passed</span> · <span class="fail-text">\(counts.failed) failed</span> · \
      <span class="muted">\(counts.skipped) skipped</span>\(exit)\(log)</p>
      \(video)
      </section>
      """
  }

  private func changesSection() -> String {
    var body: [String] = []
    switch report.comparison {
    case .none(let reason):
      body.append("<p class=\"empty\">Nothing to compare with: \(HTML.escape(reason)).</p>")
    case .isBaseline:
      body.append("<p class=\"empty\">This run is the accepted run, so there is nothing to compare yet. Later runs list what differs from it here.</p>")
    case .against(let comparison):
      for device in comparison.uncomparedDevices {
        body.append("<p class=\"banner warn\">\(HTML.escape(device.displayName)) was not compared: one of the two runs has no results for it.</p>")
      }
      if !comparison.flowSets.addedFlows {
        body.append("<p class=\"banner info\">The accepted run used a flow filter, so flows it did not run are not listed as new.</p>")
      }
      if !comparison.flowSets.removedFlows {
        body.append("<p class=\"banner info\">This run used a flow filter, so flows it did not run are not listed as removed.</p>")
      }
      if comparison.changes.isEmpty {
        body.append("<p class=\"empty nothing\">Nothing changed since \(HTML.escape(comparison.runID)).</p>")
      } else {
        body.append(contentsOf: comparison.changes.map(change))
      }
    }
    return """
      <section id="changes" class="panel" data-view="changes" aria-labelledby="changes-title">
      <h2 id="changes-title">Changes</h2>
      \(body.joined(separator: "\n"))
      </section>
      """
  }

  private func change(_ change: FlowChange) -> String {
    let badge: String
    switch change.delta {
    case .added: badge = "<span class=\"badge info\">new flow</span>"
    case .removed: badge = "<span class=\"badge warn\">removed flow</span>"
    case .changed: badge = change.outcome.map(outcomeDelta) ?? ""
    }
    let link = change.delta == .removed ? "" : " <a href=\"#\(flowAnchor(change.key))\">in all results</a>"
    let steps = change.steps.map { stepChange($0, device: change.device, flowKey: change.key) }.joined()
    return """
      <article class="change">
      <h3>\(HTML.escape(change.device.displayName)) · \(HTML.escape(change.title)) \(badge)</h3>
      <p class="muted"><code>\(HTML.escape(change.key))</code>\(link)</p>
      \(steps.isEmpty ? "" : "<ol class=\"step-changes\">\(steps)</ol>")
      </article>
      """
  }

  private func outcomeDelta(_ delta: OutcomeDelta) -> String {
    "<span class=\"badge \(outcomeClass(delta.to))\">\(HTML.escape(delta.from.rawValue)) → \(HTML.escape(delta.to.rawValue))</span>"
  }

  private func stepChange(_ step: StepChange, device: DeviceKind, flowKey: String) -> String {
    let chips = step.deltas.map(deltaChip).joined(separator: " ")
    let audit = step.deltas.compactMap { delta -> String? in
      guard case .audit(let added, let removed) = delta else { return nil }
      let lines = added.map { "<li class=\"fail-text\">+ \(HTML.escape($0))</li>" } + removed.map { "<li class=\"pass-text\">− \(HTML.escape($0))</li>" }
      return "<ul class=\"audit\">\(lines.joined())</ul>"
    }.joined()
    let label = "\(device.displayName) · \(flowKey) · \(String(format: "%02d", step.index)) \(step.title)"
    var figures: [String] = []
    if let baseline = step.baselineScreenshot { figures.append(figure(baseline, caption: "Accepted", alt: "Accepted screenshot of \(label)")) }
    if let current = step.screenshot { figures.append(figure(current, caption: "Current", alt: "Current screenshot of \(label)")) }
    if let diff = step.diffImage { figures.append(figure(diff, caption: "Difference (red)", alt: "Pixel difference for \(label)")) }
    let stepKey = "\(device.rawValue)/\(flowKey)/\(step.index)-\(step.title)"
    return """
      <li class="step-change">
      <h4>\(String(format: "%02d", step.index)) \(HTML.escape(step.title)) \(chips)</h4>
      \(step.expected.isEmpty ? "" : "<p class=\"expected\">\(HTML.escape(step.expected))</p>")
      \(audit)
      \(figures.isEmpty ? "" : "<div class=\"compare\">\(figures.joined())</div>")
      \(review(key: stepKey, label: label, scope: "c"))
      </li>
      """
  }

  private func deltaChip(_ delta: StepDelta) -> String {
    switch delta {
    case .added: "<span class=\"badge info\">new step</span>"
    case .removed: "<span class=\"badge warn\">removed step</span>"
    case .outcome(let outcome): outcomeDelta(outcome)
    case .screenshot(.changed(let fraction)): "<span class=\"badge info\">screenshot changed (\(String(format: "%.2f", fraction * 100))% of pixels)</span>"
    case .screenshot(.resized(let from, let to)): "<span class=\"badge info\">screenshot size \(from) → \(to)</span>"
    case .screenshot(.added): "<span class=\"badge info\">new screenshot</span>"
    case .screenshot(.removed): "<span class=\"badge warn\">screenshot missing</span>"
    case .screenshot(.unreadable): "<span class=\"badge warn\">screenshot unreadable</span>"
    case .audit: "<span class=\"badge warn\">audit issues changed</span>"
    }
  }

  private func figure(_ path: String, caption: String, alt: String) -> String {
    """
    <figure><a href="\(HTML.href(path))" target="_blank" rel="noopener"><img src="\(HTML.href(path))" alt="\(HTML.escape(alt))" loading="lazy"></a>\
    <figcaption>\(HTML.escape(caption))</figcaption></figure>
    """
  }

  private var flowKeys: [(key: String, title: String)] {
    var seen = Set<String>()
    var keys: [(key: String, title: String)] = []
    for device in report.devices.sorted(by: { $0.kind < $1.kind }) {
      for flow in device.flows where seen.insert(flow.key).inserted { keys.append((flow.key, flow.title)) }
    }
    return keys
  }

  private func allSection() -> String {
    let flows = flowKeys.map(flowArticle).joined(separator: "\n")
    let empty = flowKeys.isEmpty ? "<p class=\"empty\">No tests reported results in this run.</p>" : ""
    return """
      <section id="all" class="panel" data-view="all" aria-labelledby="all-title">
      <h2 id="all-title">All results</h2>
      \(empty)
      \(flows)
      </section>
      """
  }

  private func flowAnchor(_ key: String) -> String { "flow-\(HTML.token(key))" }

  private func flowArticle(_ entry: (key: String, title: String)) -> String {
    let runs = report.devices.sorted(by: { $0.kind < $1.kind })
    let sample = runs.compactMap { $0.flow(entry.key) }.first
    var meta: [String] = ["<code>\(HTML.escape(entry.key))</code>"]
    if let sample {
      if !sample.tags.isEmpty { meta.append("tags: \(HTML.escape(sample.tags.joined(separator: ", ")))") }
      if !sample.checklist.isEmpty { meta.append("checklist: \(HTML.escape(sample.checklist.joined(separator: ", ")))") }
      if let scenario = sample.scenario { meta.append("scenario: \(HTML.escape(scenario))") }
    }
    let columns = runs.map { device in
      guard let flow = device.flow(entry.key) else {
        let name = HTML.escape(device.kind.displayName)
        let note = device.status.hasResults ? "Not run on \(name)." : "No results from \(name) in this run."
        return "<div class=\"column absent\"><h4>\(name)</h4><p class=\"muted\">\(note)</p></div>"
      }
      return column(flow, device: device.kind)
    }.joined()
    return """
      <article class="flow" id="\(flowAnchor(entry.key))">
      <h3>\(HTML.escape(entry.title))</h3>
      <p class="muted">\(meta.joined(separator: " · "))</p>
      <div class="columns">\(columns)</div>
      </article>
      """
  }

  private func column(_ flow: FlowReport, device: DeviceKind) -> String {
    let anchor = "\(device.rawValue)-\(HTML.token(flow.key))"
    var parts: [String] = []
    var heading = "<h4>\(HTML.escape(device.displayName)) <span class=\"badge \(outcomeClass(flow.outcome))\">\(HTML.escape(flow.outcome.rawValue))</span>"
    if let duration = flow.durationSeconds { heading += " <span class=\"muted\">\(HTML.escape(HTML.duration(duration)))</span>" }
    parts.append(heading + "</h4>")
    if let test = flow.testIdentifier { parts.append("<p class=\"muted\"><code>\(HTML.escape(test))</code></p>") }
    if !flow.hasManifest { parts.append("<p class=\"banner info\">No flow manifest: only the test's outcome is known.</p>") }
    if let skip = flow.skipMessage { parts.append("<p class=\"muted\">\(HTML.escape(skip))</p>") }
    if !flow.notes.isEmpty { parts.append("<ul class=\"notes muted\">\(flow.notes.map { "<li>\(HTML.escape($0))</li>" }.joined())</ul>") }
    if !flow.failures.isEmpty { parts.append("<ul class=\"failures\">\(flow.failures.map(failureItem).joined())</ul>") }
    if flow.videos.isEmpty {
      if flow.hasManifest { parts.append("<p class=\"muted\">No video.</p>") }
    } else {
      for (index, video) in flow.videos.enumerated() {
        parts.append("<video id=\"video-\(anchor)-\(index)\" controls preload=\"metadata\" src=\"\(HTML.href(video.path))\"></video>")
      }
    }
    if !flow.steps.isEmpty { parts.append("<ol class=\"steps\">\(flow.steps.map { step($0, flow: flow, device: device, anchor: anchor) }.joined())</ol>") }
    return "<div class=\"column\">\(parts.joined(separator: "\n"))</div>"
  }

  private func failureItem(_ failure: FailureReport) -> String {
    let location = failure.location.map { " <code>\(HTML.escape($0))</code>" } ?? ""
    return "<li class=\"fail-text\">\(HTML.escape(failure.message))\(location)</li>"
  }

  private func step(_ step: StepReport, flow: FlowReport, device: DeviceKind, anchor: String) -> String {
    let label = "\(device.displayName) · \(flow.key) · \(String(format: "%02d", step.index)) \(step.title)"
    var parts = [
      "<h5>\(String(format: "%02d", step.index)) \(HTML.escape(step.title)) <span class=\"badge \(outcomeClass(step.outcome))\">\(HTML.escape(step.outcome.rawValue))</span></h5>"
    ]
    if !step.expected.isEmpty { parts.append("<p class=\"expected\">\(HTML.escape(step.expected))</p>") }
    if let failure = step.failure { parts.append("<ul class=\"failures\">\(failureItem(failure))</ul>") }
    if !step.audit.isEmpty {
      let issues = step.audit.map { "<li>\(HTML.escape(RunComparer.auditLine($0)))</li>" }.joined()
      parts.append("<details class=\"audit\"><summary>\(step.audit.count) accessibility audit issue\(step.audit.count == 1 ? "" : "s")</summary><ul>\(issues)</ul></details>")
    }
    if !step.missingIdentifiers.isEmpty {
      let missing = step.missingIdentifiers.map { "<li><code>\(HTML.escape($0))</code></li>" }.joined()
      parts.append("<div class=\"missing\"><p class=\"fail-text\">Missing identifiers:</p><ul>\(missing)</ul></div>")
    }
    if let screenshot = step.screenshot {
      let image = "<img src=\"\(HTML.href(screenshot))\" alt=\"Screenshot of \(HTML.escape(label))\" loading=\"lazy\">"
      parts.append("<a class=\"thumb\" href=\"\(HTML.href(screenshot))\" target=\"_blank\" rel=\"noopener\">\(image)</a>")
    } else {
      parts.append("<p class=\"muted no-shot\">No screenshot.</p>")
    }
    if let seek = step.seek, flow.videos.indices.contains(seek.video) {
      let seconds = String(format: "%.1f", seek.seconds)
      let href = HTML.href(flow.videos[seek.video].path, fragment: "t=\(seconds)")
      let text = "Play from this step (\(HTML.clock(seek.seconds)))"
      parts.append("<a class=\"seek\" href=\"\(href)\" data-video=\"video-\(anchor)-\(seek.video)\" data-t=\"\(seconds)\">\(text)</a>")
    }
    parts.append(review(key: "\(device.rawValue)/\(flow.key)/\(step.reviewKey)", label: label, scope: "a"))
    return "<li class=\"step\">\(parts.joined(separator: "\n"))</li>"
  }

  private func review(key: String, label: String, scope: String) -> String {
    let name = "review-\(scope)-\(HTML.token(key))"
    let escapedKey = HTML.escape(key)
    return """
      <fieldset class="review" data-review-key="\(escapedKey)" data-review-label="\(HTML.escape(label))">
      <legend>Manual check</legend>
      <label><input type="radio" name="\(name)" value="right"> Looks right</label>
      <label><input type="radio" name="\(name)" value="wrong"> Looks wrong</label>
      <label class="note">Note <textarea rows="1"></textarea></label>
      </fieldset>
      """
  }

  private func outcomeClass(_ outcome: Outcome) -> String {
    switch outcome {
    case .passed, .expectedFailure: "pass"
    case .failed, .unknown: "fail"
    case .skipped: "skip"
    }
  }
}
