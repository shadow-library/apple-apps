import Foundation
import UITestReportCore

let usage = """
  Usage: uitest-report build --run-dir <dir> [--against <run-id>] [--accept-first true] [--accepted-link accepted[-<variant>]]
         uitest-report prune --app-dir <dir> [--keep <n>]
         uitest-report blank --file <png>
         uitest-report golden check --shots <dir> --goldens <dir> [--diffs <dir>]
         uitest-report golden accept --shots <dir> --goldens <dir>
         uitest-report audit check --run-dir <dir> --baseline <json>
         uitest-report audit accept --run-dir <dir> --baseline <json> --app <App>

  build   writes manifest.json and index.html into the run directory (contract K4) and prints the page's path; with --accept-first true
          the run becomes the accepted run (the --accepted-link, default accepted) when there is none yet and it is a whole run that passed:
          setup finished, not interrupted, no --flows, results from every device and no failed flow.
  prune   deletes runs recorded in <app-dir>/runs.txt beyond the newest <n> (default 10), never an accepted one, and prints each deleted id.
  blank   exits 1 when the PNG is one colour below its status bar (a frame taken before the page drew), 0 otherwise, 2 when unreadable.
  golden  check compares each golden PNG with the shot of the same name, shrunk to the golden's size, and exits 1 on any difference;
          accept writes every shot as a golden at the 1x size, refusing blank or oddly sized shots; both exit 2 without PNGs to read.
  audit   check lists the run's accessibility-audit issues the baseline does not accept and exits 1 when there are any
          (2 when the run or the baseline cannot be read);
          accept records every flow the run audited in the baseline, keeping the flows it did not run.
  """

func fail(_ message: String, status: Int32 = 2) -> Never {
  FileHandle.standardError.write(Data("uitest-report: \(message)\n".utf8))
  exit(status)
}

func options(_ arguments: ArraySlice<String>) -> [String: String] {
  var values: [String: String] = [:]
  var remaining = arguments
  while let flag = remaining.popFirst() {
    guard flag.hasPrefix("--"), let value = remaining.popFirst() else { fail("expected --<option> <value>, got '\(flag)'\n\(usage)") }
    values[String(flag.dropFirst(2))] = value
  }
  return values
}

let arguments = CommandLine.arguments.dropFirst()
guard let command = arguments.first else { fail(usage) }
let values = ["golden", "audit"].contains(command) ? [:] : options(arguments.dropFirst())

func loadReport(runDirectory: String) -> RunReport {
  let url = URL(filePath: runDirectory, directoryHint: .isDirectory).appending(path: RunReport.fileName)
  guard let data = try? Data(contentsOf: url) else { fail("no \(RunReport.fileName) in \(runDirectory); build the report first", status: 2) }
  do throws(ReportError) {
    return try RunReport.decode(data)
  } catch {
    fail(error.description, status: 2)
  }
}

func loadBaseline(_ path: String, app: String?) -> AuditBaseline {
  guard let data = try? Data(contentsOf: URL(filePath: path)) else {
    guard let app else { fail("no audit baseline at \(path)", status: 2) }
    return AuditBaseline(app: app)
  }
  do throws(ReportError) {
    return try AuditBaseline.decode(data)
  } catch {
    fail(error.description, status: 2)
  }
}

func pngNames(in directory: String) -> [String] {
  ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).filter { $0.hasSuffix(".png") }.sorted()
}

func describe(_ result: GoldenCheck.Result) -> String {
  switch result {
  case .matching(let fraction): String(format: "matching %.3f%%", fraction * 100)
  case .accepted: "accepted"
  case .changed(let fraction): String(format: "changed %.2f%%", fraction * 100)
  case .missingShot: "missing shot"
  case .blankShot: "blank shot"
  case .wrongSize(let size): "unexpected size \(size)"
  case .unreadable: "unreadable"
  }
}

func golden(_ action: String, _ values: [String: String]) -> Never {
  guard let shots = values["shots"], let goldens = values["goldens"] else { fail("golden needs --shots and --goldens\n\(usage)") }
  let shotsURL = URL(filePath: shots, directoryHint: .isDirectory)
  let goldensURL = URL(filePath: goldens, directoryHint: .isDirectory)
  var failed = 0
  switch action {
  case "check":
    let names = pngNames(in: goldens)
    guard !names.isEmpty else { fail("no golden PNGs in \(goldens)", status: 2) }
    for name in names {
      let diff = values["diffs"].map { URL(filePath: $0, directoryHint: .isDirectory).appending(path: name) }
      let result = GoldenCheck.compare(shot: shotsURL.appending(path: name), golden: goldensURL.appending(path: name), diffOutput: diff)
      if !result.isPassing { failed += 1 }
      print("\(describe(result))\t\(name)")
    }
  case "accept":
    let names = pngNames(in: shots)
    guard !names.isEmpty else { fail("no shots in \(shots)", status: 2) }
    for name in names {
      let result = GoldenCheck.accept(shot: shotsURL.appending(path: name), as: goldensURL.appending(path: name))
      if !result.isPassing { failed += 1 }
      print("\(describe(result))\t\(name)")
    }
  default:
    fail("unknown golden action '\(action)'\n\(usage)")
  }
  exit(failed == 0 ? 0 : 1)
}

func audit(_ action: String, _ values: [String: String]) -> Never {
  guard let runDirectory = values["run-dir"], let path = values["baseline"] else { fail("audit needs --run-dir and --baseline\n\(usage)") }
  let report = loadReport(runDirectory: runDirectory)
  switch action {
  case "check":
    let verdict = loadBaseline(path, app: nil).verdict(for: report)
    for finding in verdict.gone { print("accepted but gone\t\(finding.device.rawValue)\t\(finding.flow)\t\(finding.issue.summary)") }
    for finding in verdict.new { print("new\t\(finding.device.rawValue)\t\(finding.flow)\t\(finding.issue.summary)") }
    exit(verdict.new.isEmpty ? 0 : 1)
  case "accept":
    guard let app = values["app"] else { fail("audit accept needs --app\n\(usage)") }
    let merged = loadBaseline(path, app: app).accepting(report)
    let data: Data
    do throws(ReportError) {
      data = try merged.jsonData()
    } catch {
      fail(error.description, status: 2)
    }
    do {
      try data.write(to: URL(filePath: path), options: .atomic)
    } catch {
      fail("could not write \(path): \(error.localizedDescription)", status: 2)
    }
    exit(0)
  default:
    fail("unknown audit action '\(action)'\n\(usage)")
  }
}

switch command {
case "blank":
  guard let file = values["file"] else { fail("blank needs --file\n\(usage)") }
  guard let image = RGBAImage.load(URL(filePath: file)) else { fail("could not read \(file)", status: 2) }
  exit(BlankFrame.isBlank(image) ? 1 : 0)
case "golden", "audit":
  guard let action = arguments.dropFirst().first else { fail(usage) }
  let actionValues = options(arguments.dropFirst(2))
  if command == "golden" { golden(action, actionValues) } else { audit(action, actionValues) }
case "build":
  guard let runDirectory = values["run-dir"] else { fail("build needs --run-dir\n\(usage)") }
  let acceptedLink = values["accepted-link"] ?? ReportBuilder.defaultAcceptedLink
  guard ReportBuilder.isValidAcceptedLink(acceptedLink) else { fail("--accepted-link must be accepted or accepted-<a-z, 0-9 and ->") }
  let builder = ReportBuilder(
    runDirectory: URL(filePath: runDirectory, directoryHint: .isDirectory).standardizedFileURL, tool: XcrunResultBundleTool(), against: values["against"],
    acceptsFirstRun: values["accept-first"] == "true", acceptedLinkName: acceptedLink)
  do throws(ReportError) {
    let report = try builder.build()
    for device in report.devices {
      for warning in device.warnings { FileHandle.standardError.write(Data("uitest-report: \(device.kind.rawValue): \(warning)\n".utf8)) }
    }
    if case .none(let reason) = report.comparison, reason.hasPrefix("the accepted run") {
      FileHandle.standardError.write(Data("uitest-report: warning: not compared: \(reason)\n".utf8))
    }
    print(builder.indexURL.path(percentEncoded: false))
  } catch {
    fail(error.description, status: 1)
  }
case "prune":
  guard let appDirectory = values["app-dir"] else { fail("prune needs --app-dir\n\(usage)") }
  guard let keep = Int(values["keep"] ?? String(RunRetention.defaultKeep)), keep >= 1 else { fail("--keep needs a whole number of at least 1") }
  do throws(ReportError) {
    let retention = try RunRetention.prune(appDirectory: URL(filePath: appDirectory, directoryHint: .isDirectory).standardizedFileURL, keep: keep)
    for id in retention.deleted { print(id) }
  } catch {
    fail(error.description, status: 1)
  }
case "-h", "--help", "help":
  print(usage)
default:
  fail("unknown command '\(command)'\n\(usage)")
}
