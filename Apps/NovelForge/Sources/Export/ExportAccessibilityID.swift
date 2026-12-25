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

  static let alertOK = "novelforge.export.alert.ok"
  static let optionsCount = "novelforge.export.options.count"
  static let optionsDrafts = "novelforge.export.options.drafts"
  static let optionsLeftOut = "novelforge.export.options.left-out"
  static let optionsCancel = "novelforge.export.options.cancel"
  static let optionsConfirm = "novelforge.export.options.confirm"

  static let fixed: [String] = [
    menu,
    manuscript,
    package,
    project,
    importButton,
    importConfirm,
    importCancel,
    importAlertOK,
    alertOK,
    optionsCount,
    optionsDrafts,
    optionsLeftOut,
    optionsCancel,
    optionsConfirm,
  ]
}
