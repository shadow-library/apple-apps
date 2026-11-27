import ShadowCore
import SwiftUI

extension View {
  func shellID(_ id: ShellAccessibilityID, row: String? = nil) -> some View {
    accessibilityIdentifier(row.map(id.row) ?? id.id)
  }
}
