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

  static func quickNote(_ chosen: TemplateID?, among templates: [TemplateSummary]) -> String {
    switch QuickNote(chosen, among: templates) {
    case .template(_, hasForm: true): String(localized: "Quick Note asks this template’s questions first.", table: "Settings")
    case .blank where chosen != nil: String(localized: "The template you chose isn’t there anymore, so Quick Note makes an empty page.", table: "Settings")
    case .template, .blank: String(localized: "Quick Note makes a page at the top of your workspace and opens it.", table: "Settings")
    }
  }
}
