import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ManageShelvesSheet: View {
  let library: ReaderLibrary
  @Environment(\.dismiss) private var dismiss
  @State private var shelves = ReadObserver<ShelfList>()
  @State private var newName = ""
  @State private var renaming: ShelfRecord?
  @State private var renameText = ""
  @State private var deleting: ShelfRecord?
  @State private var failure: PresentedError?
  @FocusState private var isNameFocused: Bool

  var body: some View {
    List {
      Section {
        HStack(spacing: Spacing.space2) {
          TextField(text: $newName, prompt: Text("New shelf name", tableName: "Library").shadowPrompt()) { Text("New shelf name", tableName: "Library") }
            .focused($isNameFocused)
            .onSubmit(create)
            .accessibilityIdentifier(LibraryAccessibilityID.shelvesName)
          Button(action: create) { Text("Add", tableName: "Library") }
            .buttonStyle(.shadowTinted)
            .disabled(trimmedName.isEmpty || isTaken(trimmedName))
            .accessibilityIdentifier(LibraryAccessibilityID.shelvesAdd)
        }
      } footer: {
        if isTaken(trimmedName) {
          ShadowSectionFooter(Text("You already have a shelf with this name.", tableName: "Library")).accessibilityIdentifier(LibraryAccessibilityID.shelvesTaken)
        }
      }
      Section {
        switch shelves.state {
        case .loading: ProgressView()
        case .failed(let error): error.text
        case .loaded(let list):
          if list.shelves.isEmpty {
            Text("Shelves group novels your own way, beside the reading status.", tableName: "Library")
              .foregroundStyle(ShadowColor.textSecondary)
              .accessibilityIdentifier(LibraryAccessibilityID.shelvesEmpty)
          }
          ForEach(list.shelves, id: \.shelf.id) { summary in
            row(summary)
          }
          .onMove { from, to in move(list, from: from, to: to) }
        }
      } header: {
        ShadowSectionHeader(Text("Shelves", tableName: "Library"))
      } footer: {
        ShadowSectionFooter(Text("Deleting a shelf keeps its novels in your library.", tableName: "Library"))
      }
    }
    .task { await shelves.run { library.reads.observeShelves() } }
    .shadowSheetHeader(Text("Manage Shelves", tableName: "Library"), cancel: done)
    .shadowAlert(
      Text("Rename shelf", tableName: "Library"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming
    ) { shelf in
      TextField(text: $renameText, prompt: Text("Name", tableName: "Library").shadowPrompt()) { Text("Name", tableName: "Library") }
        .accessibilityIdentifier(LibraryAccessibilityID.renameName)
      Button {
        rename(shelf)
      } label: {
        Text("Rename", tableName: "Library")
      }
      .disabled(Self.trimmed(renameText).isEmpty)
      .accessibilityIdentifier(LibraryAccessibilityID.renameConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.renameCancel)
    }
    .shadowAlert(
      Text("Delete this shelf?", tableName: "Library"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
    ) { shelf in
      Button(role: .destructive) {
        delete(shelf)
      } label: {
        Text("Delete Shelf", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.deleteShelfConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Library")
      }
      .accessibilityIdentifier(LibraryAccessibilityID.deleteShelfCancel)
    } message: { shelf in
      Text("“\(shelf.name)” is deleted on every device. Its novels stay in your library.", tableName: "Library")
    }
    .libraryFailureAlert($failure)
  }

  private var done: ShadowSheetCancel {
    ShadowSheetCancel(Text("Done", tableName: "Library"), identifier: LibraryAccessibilityID.shelvesDone) { dismiss() }
  }

  private var trimmedName: String { Self.trimmed(newName) }

  private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func isTaken(_ name: String, except shelf: UUID? = nil) -> Bool {
    shelves.state.value?.isTaken(name, except: shelf) ?? false
  }

  private func row(_ summary: ShelfSummary) -> some View {
    HStack(spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: summary.shelf.name).foregroundStyle(ShadowColor.textPrimary)
        Text("\(summary.count) novels", tableName: "Library").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(LibraryAccessibilityID.manageShelf(summary.shelf.id))
      Spacer(minLength: 0)
      Button {
        renameText = summary.shelf.name
        renaming = summary.shelf
      } label: {
        Label {
          Text("Rename", tableName: "Library")
        } icon: {
          Image(systemName: "pencil")
        }
        .labelStyle(.iconOnly)
      }
      .buttonStyle(.borderless)
      .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
      .accessibilityIdentifier(LibraryAccessibilityID.renameShelf(summary.shelf.id))
      Button(role: .destructive) {
        deleting = summary.shelf
      } label: {
        Label {
          Text("Delete", tableName: "Library")
        } icon: {
          Image(systemName: "trash")
        }
        .labelStyle(.iconOnly)
      }
      .buttonStyle(.borderless)
      .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
      .accessibilityIdentifier(LibraryAccessibilityID.deleteShelf(summary.shelf.id))
    }
  }

  private func create() {
    let name = trimmedName
    guard !name.isEmpty, !isTaken(name) else { return }
    newName = ""
    perform { _ = try await library.writes.createShelf(named: name) }
  }

  private func rename(_ shelf: ShelfRecord) {
    let name = Self.trimmed(renameText)
    guard !name.isEmpty, name != shelf.name else { return }
    guard !isTaken(name, except: shelf.id) else {
      Task { failure = PresentedError(headline: String(localized: "You already have a shelf with this name.", table: "Library"), detail: nil) }
      return
    }
    perform { try await library.writes.renameShelf(shelf.id, to: name) }
  }

  private func delete(_ shelf: ShelfRecord) {
    perform { try await library.writes.deleteShelf(shelf.id) }
  }

  private func move(_ list: ShelfList, from: IndexSet, to: Int) {
    var ids = list.shelves.map(\.shelf.id)
    ids.move(fromOffsets: from, toOffset: to)
    perform { try await library.writes.reorderShelves(ids) }
  }

  private func perform(_ work: @escaping () async throws -> Void) {
    Task {
      do {
        try await work()
      } catch {
        failure = LibraryErrors.presented(error)
      }
    }
  }
}

extension ShelfList {
  nonisolated func isTaken(_ name: String, except shelf: UUID? = nil) -> Bool {
    shelves.contains { $0.shelf.id != shelf && $0.shelf.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
  }
}
