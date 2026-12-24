import FolioCore
import Foundation

@testable import Folio

nonisolated enum TemplateBench {
  /// March 9, 2026.
  static let monday = CivilDate(dayNumber: 20521)

  static func context(on day: CivilDate = monday, parent: String = "", language: TemplateLanguage = .english) -> TemplateContext {
    TemplateContext(day: day, minute: 600, madeAt: 0, language: language, parentTitle: parent)
  }

  static func workspace() throws -> FolioWorkspace { FolioWorkspace(try FolioStore.openInMemory()) }
}
