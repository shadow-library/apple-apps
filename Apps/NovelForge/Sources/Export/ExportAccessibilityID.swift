import Foundation

nonisolated enum ExportAccessibilityID {
  static let menu = "novelforge.export.overview.menu"
  static let manuscript = "novelforge.export.overview.manuscript"
  static let package = "novelforge.export.overview.package"

  static let fixed: [String] = [
    menu,
    manuscript,
    package,
  ]
}
