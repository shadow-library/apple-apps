import FolioCore
import Observation
import ShadowDesignSystem
import SwiftUI

/// Changes tags, and holds what is asked about one before it changes. A menu cannot hold a question, so the screen the menu is on asks it.
@MainActor
@Observable
final class TagEditing {
  fileprivate(set) var renaming: TagRecord?
  fileprivate var name = ""
  fileprivate(set) var merging: TagRecord?
  fileprivate(set) var deleting: TagRecord?
  /// A name another tag has: the two can become one.
  fileprivate(set) var taken: TakenName?

  let services: FolioServices
  let window: FolioWindowModel
  let work = SheetWork()
  private let toasts: ShadowToastCenter

  /// A sheet passes toasts of its own, since the window's are under it.
  init(services: FolioServices, window: FolioWindowModel, toasts: ShadowToastCenter? = nil) {
    self.services = services
    self.window = window
    self.toasts = toasts ?? window.toasts
  }

  private var writes: TagWrites { TagWrites(services.workspace) }
  private var navigator: FolioNavigator { window.navigator }

  func askName(of tag: TagRecord) {
    name = tag.name
    renaming = tag
  }

  func askMerge(of tag: TagRecord) { merging = tag }
  func askDelete(of tag: TagRecord) { deleting = tag }

  func setColor(_ color: FolioColor, of tag: TagRecord) { work.add { [writes] in try await writes.setColor(color, of: tag.id) } }

  func create(_ name: String, then: @escaping @MainActor () -> Void) {
    work.add { [writes] in
      _ = try await writes.create(name)
      then()
    }
  }

  fileprivate func rename(_ tag: TagRecord) {
    let name = name
    work.add { [self] in
      do {
        try await writes.rename(tag.id, to: name)
      } catch let error as FolioError where error.reason == .tagNameTaken {
        guard let other = services.library.tags?.tag(named: name), other.id != tag.id else { throw error }
        taken = TakenName(tag: tag, other: other)
      }
    }
  }

  func merge(_ tag: TagRecord, into other: TagRecord) {
    work.add { [self] in
      try await writes.merge(tag.id, into: other.id)
      if navigator.place == .tag(tag.id) { navigator.open(.tag(other.id)) }
      toasts.show(ShadowToast(LocalizedStringResource("Merged into “\(other.name)”.", table: "Workspace"), systemImage: "arrow.triangle.merge"))
    }
  }

  fileprivate func delete(_ tag: TagRecord) {
    work.add { [self] in
      guard let deleted = try await writes.delete(tag.id) else { return }
      let wasShown = navigator.place == .tag(tag.id)
      if wasShown { navigator.open(.home) }
      let undo = ShadowToastButton(LocalizedStringResource("Undo", table: "Workspace"), identifier: LibraryAccessibilityID.toastUndo) { [self] in
        work.add { [self] in
          try await writes.restore(deleted)
          if wasShown, navigator.place == .home { navigator.open(.tag(tag.id)) }
        }
      }
      toasts.show(ShadowToast(LocalizedStringResource("Tag deleted.", table: "Workspace"), systemImage: "tag.slash", action: undo))
    }
  }

  struct TakenName {
    let tag: TagRecord
    let other: TagRecord
  }
}

/// Everything that can be done with a tag.
struct TagActionsMenu: View {
  let tag: TagRecord
  let editing: TagEditing

  var body: some View {
    Button {
      editing.askName(of: tag)
    } label: {
      Label(title: { Text("Rename…", tableName: "Workspace") }, icon: { Image(systemName: "pencil") })
    }
    .accessibilityIdentifier(LibraryAccessibilityID.tagMenuRename)
    Menu {
      if tag.hasUnknownColor { NewerMenuChoice() }
      ForEach(FolioColor.allCases, id: \.self) { color in
        ShadowMenuChoice(isSelected: tag.color == color && !tag.hasUnknownColor, identifier: LibraryAccessibilityID.tagMenuColor(color.rawValue)) {
          editing.setColor(color, of: tag)
        } title: {
          Text(FolioPalette.name(color))
        }
      }
    } label: {
      Label(title: { Text("Color", tableName: "Workspace") }, icon: { Image(systemName: "paintpalette") })
    }
    .accessibilityIdentifier(LibraryAccessibilityID.tagMenuColors)
    if (editing.services.library.tags?.items.count ?? 0) > 1 {
      Button {
        editing.askMerge(of: tag)
      } label: {
        Label(title: { Text("Merge Into…", tableName: "Workspace") }, icon: { Image(systemName: "arrow.triangle.merge") })
      }
      .accessibilityIdentifier(LibraryAccessibilityID.tagMenuMerge)
    }
    Section {
      Button(role: .destructive) {
        editing.askDelete(of: tag)
      } label: {
        Label(title: { Text("Delete Tag…", tableName: "Workspace") }, icon: { Image(systemName: "trash") })
      }
      .accessibilityIdentifier(LibraryAccessibilityID.tagMenuDelete)
    }
  }
}

extension View {
  /// Shows what `editing` asks, above this view.
  func tagEditing(_ editing: TagEditing) -> some View { modifier(TagEditingModifier(editing: editing)) }
}

private struct TagEditingModifier: ViewModifier {
  @Bindable var editing: TagEditing

  func body(content: Content) -> some View {
    content
      .alert(Text("Rename tag", tableName: "Workspace"), isPresented: isPresented(\.renaming), presenting: editing.renaming) { tag in
        TextField(text: $editing.name) { Text("Name", tableName: "Workspace") }.accessibilityIdentifier(LibraryAccessibilityID.renameTagName)
        Button {
          editing.rename(tag)
        } label: {
          Text("Rename", tableName: "Workspace")
        }
        .accessibilityIdentifier(LibraryAccessibilityID.renameTagConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Workspace")
        }
        .accessibilityIdentifier(LibraryAccessibilityID.renameTagCancel)
      }
      .confirmationDialog(Text("Merge the two tags?", tableName: "Workspace"), isPresented: isPresented(\.taken), titleVisibility: .visible, presenting: editing.taken) { taken in
        Button(role: .destructive) {
          editing.merge(taken.tag, into: taken.other)
        } label: {
          Text("Merge Tags", tableName: "Workspace")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(LibraryAccessibilityID.mergeTagConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Workspace")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(LibraryAccessibilityID.mergeTagCancel)
      } message: { taken in
        Text("There is already a tag named “\(taken.other.name)”. It goes on every page tagged “\(taken.tag.name)”, which is then deleted.", tableName: "Workspace")
      }
      .confirmationDialog(Text("Delete this tag?", tableName: "Workspace"), isPresented: isPresented(\.deleting), titleVisibility: .visible, presenting: editing.deleting) { tag in
        Button(role: .destructive) {
          editing.delete(tag)
        } label: {
          Text("Delete Tag", tableName: "Workspace")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(LibraryAccessibilityID.deleteTagConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Workspace")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(LibraryAccessibilityID.deleteTagCancel)
      } message: { tag in
        Text("“\(tag.name)” is taken off every page. The pages stay.", tableName: "Workspace")
      }
      .sheet(isPresented: isPresented(\.merging)) {
        if let tag = editing.merging { MergeTagSheet(tag: tag, editing: editing).shadowTheme() }
      }
      .failureAlert(editing.work)
  }

  private func isPresented<Value>(_ value: ReferenceWritableKeyPath<TagEditing, Value?>) -> Binding<Bool> {
    Binding(get: { editing[keyPath: value] != nil }, set: { if !$0 { editing[keyPath: value] = nil } })
  }
}
