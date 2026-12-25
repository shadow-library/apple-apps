import NovelForgeCore
import SwiftUI

struct NovelActions: View {
  enum Placement {
    case toolbar
    case contextMenu
  }

  let library: LibraryModel
  let novel: NovelRecord
  let placement: Placement

  var body: some View {
    Button {
      library.present(.edit(novel))
    } label: {
      Label(title: { Text("Edit…", tableName: "Library") }, icon: { Image(systemName: "pencil") })
    }
    .accessibilityIdentifier(identifier(.edit))
    Button {
      library.present(.clone(novel))
    } label: {
      Label(title: { Text("New Novel from This Story Bible…", tableName: "Library") }, icon: { Image(systemName: "books.vertical") })
    }
    .accessibilityIdentifier(identifier(.clone))
    if placement == .contextMenu { Divider() }
    if novel.archived {
      Button {
        Task { await library.restore(novel.id) }
      } label: {
        Label(title: { Text("Restore", tableName: "Library") }, icon: { Image(systemName: "tray.and.arrow.up") })
      }
      .accessibilityIdentifier(identifier(.restore))
      Button(role: .destructive) {
        library.deleting = novel
      } label: {
        Label(title: { Text("Delete…", tableName: "Library") }, icon: { Image(systemName: "trash") })
      }
      .accessibilityIdentifier(identifier(.delete))
    } else {
      Button {
        Task { await library.archive(novel.id) }
      } label: {
        Label(title: { Text("Archive", tableName: "Library") }, icon: { Image(systemName: "archivebox") })
      }
      .accessibilityIdentifier(identifier(.archive))
    }
  }

  private func identifier(_ action: LibraryAccessibilityID.NovelAction) -> String {
    LibraryAccessibilityID.action(action, in: placement == .toolbar ? .toolbar : .contextMenu)
  }
}
