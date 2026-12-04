import Foundation

/// The runner records each run it creates in `runs.txt` (oldest first); only names found there are ever deleted, never a directory found by listing.
public struct RunRetention: Equatable, Sendable {
  public static let indexFileName = "runs.txt"
  public static let defaultKeep = 10

  public var kept: [String]
  public var deleted: [String]

  public static func select(index: [String], accepted: String?, keep: Int) -> RunRetention {
    select(index: index, accepted: Set(accepted.map { [$0] } ?? []), keep: keep)
  }

  static func acceptedRuns(in appDirectory: URL) -> Set<String> {
    let fileManager = FileManager.default
    let names = (try? fileManager.contentsOfDirectory(atPath: appDirectory.path(percentEncoded: false))) ?? []
    return Set(
      names.filter(ReportBuilder.isValidAcceptedLink).compactMap { name in
        (try? fileManager.destinationOfSymbolicLink(atPath: appDirectory.appending(path: name).path(percentEncoded: false))).map { URL(filePath: $0).lastPathComponent }
      })
  }

  public static func select(index: [String], accepted: Set<String>, keep: Int) -> RunRetention {
    var seen = Set<String>()
    let unique = index.filter { seen.insert($0).inserted }
    let valid = unique.filter(RunID.isValid)
    let recent = Set(valid.suffix(max(keep, 0)))
    var kept: [String] = []
    var deleted: [String] = []
    for id in unique {
      if !RunID.isValid(id) || recent.contains(id) || accepted.contains(id) { kept.append(id) } else { deleted.append(id) }
    }
    return RunRetention(kept: kept, deleted: deleted)
  }

  public static func parseIndex(_ text: String) -> [String] {
    text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  public static func prune(appDirectory: URL, keep: Int) throws(ReportError) -> RunRetention {
    let indexURL = appDirectory.appending(path: indexFileName)
    let fileManager = FileManager.default
    guard let text = try? String(contentsOf: indexURL, encoding: .utf8) else { return RunRetention(kept: [], deleted: []) }
    let selection = select(index: parseIndex(text), accepted: acceptedRuns(in: appDirectory), keep: keep)
    for id in selection.deleted {
      let directory = appDirectory.appending(path: id, directoryHint: .isDirectory)
      let attributes = try? fileManager.attributesOfItem(atPath: directory.path(percentEncoded: false))
      guard attributes?[.type] as? FileAttributeType == .typeDirectory else { continue }
      do {
        try fileManager.removeItem(at: directory)
      } catch {
        throw .fileSystem("could not remove run \(id): \(error.localizedDescription)")
      }
    }
    do {
      try (selection.kept.joined(separator: "\n") + (selection.kept.isEmpty ? "" : "\n")).write(to: indexURL, atomically: true, encoding: .utf8)
    } catch {
      throw .fileSystem("could not rewrite \(indexFileName): \(error.localizedDescription)")
    }
    return selection
  }
}
