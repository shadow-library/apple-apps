import Foundation
import UITestReportCore

let usage = """
  Usage: uitest-report build --run-dir <dir> [--against <run-id>] [--accept-first true]
         uitest-report prune --app-dir <dir> [--keep <n>]

  build  writes manifest.json and index.html into the run directory (contract K4) and prints the page's path; with --accept-first true
         the run becomes the app's accepted run when there is none yet and it finished setup, was not interrupted and has results.
  prune  deletes runs recorded in <app-dir>/runs.txt beyond the newest <n> (default 10), never the accepted one, and prints each deleted id.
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
let values = options(arguments.dropFirst())

switch command {
case "build":
  guard let runDirectory = values["run-dir"] else { fail("build needs --run-dir\n\(usage)") }
  let builder = ReportBuilder(
    runDirectory: URL(filePath: runDirectory, directoryHint: .isDirectory).standardizedFileURL, tool: XcrunResultBundleTool(), against: values["against"],
    acceptsFirstRun: values["accept-first"] == "true")
  do throws(ReportError) {
    let report = try builder.build()
    for device in report.devices {
      for warning in device.warnings { FileHandle.standardError.write(Data("uitest-report: \(device.kind.rawValue): \(warning)\n".utf8)) }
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
