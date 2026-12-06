import Foundation

nonisolated enum ExportAccessibilityID {
  static let menu = "novelforge.export.overview.menu"
  static let manuscript = "novelforge.export.overview.manuscript"
  static let package = "novelforge.export.overview.package"
  static let project = "novelforge.export.overview.project"
  static let importButton = "novelforge.export.library.import"
  static let importConfirm = "novelforge.export.import.confirm"
  static let importCancel = "novelforge.export.import.cancel"
  static let importAlertOK = "novelforge.export.import.alert-ok"

  static let fixed: [String] = [
    menu,
    manuscript,
    package,
    project,
    importButton,
    importConfirm,
    importCancel,
    importAlertOK,
  ]
}
