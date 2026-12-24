import FolioCore
import Foundation

nonisolated extension TemplateLanguage {
  /// This device's way of writing dates, numbers and names of days, for everything a template fills in. Made anew each time, so that two of them compare unequal after
  /// the owner changed the language.
  static var device: TemplateLanguage {
    TemplateLanguage(.current, yes: String(localized: "Yes", table: "Shared"), no: String(localized: "No", table: "Shared"))
  }
}
