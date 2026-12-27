import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Pressed, it asks for a title first; held or opened, it offers every way to add something.
struct NewMenu: View {
  let container: PageContainer
  let identifier: String
  let actions: PageActions

  var body: some View {
    Menu {
      Group {
        Section {
          item(Text("New Page", tableName: "Workspace"), "doc.badge.plus", LibraryAccessibilityID.newMenuPage) { actions.new(.page, in: container) }
          if container == .workspace {
            item(Text("Quick Note", tableName: "Workspace"), "note.text.badge.plus", LibraryAccessibilityID.newMenuQuickNote) { actions.quickNote() }
          }
          item(Text("New Database", tableName: "Workspace"), "tablecells", LibraryAccessibilityID.newMenuDatabase) { actions.new(.database, in: container) }
          item(Text("New Folder", tableName: "Workspace"), "folder.badge.plus", LibraryAccessibilityID.newMenuFolder) { actions.new(.folder, in: container) }
        }
        Section {
          item(Text("New from Template…", tableName: "Workspace"), "square.on.square.dashed", LibraryAccessibilityID.newMenuTemplate) {
            actions.window.navigator.sheet = .templatePicker(.newPage(container))
          }
          item(Text("Import…", tableName: "Workspace"), "square.and.arrow.down", LibraryAccessibilityID.newMenuImport) { actions.window.navigator.sheet = .importFiles([]) }
        }
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("New", tableName: "Workspace") }, icon: { Image(systemName: "square.and.pencil") })
    } primaryAction: {
      actions.window.navigator.sheet = .newPage(container)
    }
    .accessibilityIdentifier(identifier)
  }

  private func item(_ title: Text, _ systemImage: String, _ identifier: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title: { title }, icon: { Image(systemName: systemImage) }) }.accessibilityIdentifier(identifier)
  }
}
