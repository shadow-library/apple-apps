import FolioCore
import Foundation

nonisolated enum SettingsWords {
  /// What a shorter stay in the trash takes with it. When is left open: a device waits until it is sure of the time and of what the others did.
  static func goingSooner(_ reach: TrashReach) -> String {
    var sentences = [String]()
    if reach.pages > 0 { sentences.append(String(localized: "\(reach.pages) pages have been in the trash that long already.", table: "Settings")) }
    if reach.templates > 0 { sentences.append(String(localized: "\(reach.templates) templates were deleted that long ago.", table: "Settings")) }
    sentences.append(String(localized: "What is deleted for good can’t be brought back.", table: "Settings"))
    return sentences.joined(separator: " ")
  }
}
