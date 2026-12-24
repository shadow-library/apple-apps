import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The settings of one property, for a column's menu, in the popover or sheet that the menu's owner presents.
struct PropertyEditor: View {
  let property: PropertyID
  let model: DatabaseModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    #if os(macOS)
      DatabasePanel(model: model, root: .field(.property(property))).environment(\.isInDatabasePopover, true)
    #else
      // On an iPad the size class inside a popover is compact as in a sheet, so it cannot tell which of the two this is.
      DatabasePanel(model: model, root: .field(.property(property))) { dismiss() }
    #endif
  }
}
