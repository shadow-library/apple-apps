import FolioCore
import PhotosUI
import QuickLook
import ShadowDesignSystem
import ShadowSync
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)
  import AppKit
#endif

/// Adds, opens, reorders and removes the files of a cell.
struct FilesCellEditor: View {
  let cell: EditedCell
  let property: PropertyID
  @State private var files: [FileReference]
  @State private var isShown = false
  @State private var isChoosingFiles = false
  @State private var isChoosingPhotos = false
  @State private var adding = 0
  @State private var preview: URL?
  @State private var isTargeted = false
  @Environment(FolioServices.self) private var services

  init(cell: EditedCell, property: PropertyID) {
    self.cell = cell
    self.property = property
    _files = State(initialValue: cell.value.heldFiles)
  }

  private var window: FolioWindowModel { cell.changes.window }

  var body: some View {
    CellView(value: files.isEmpty ? .empty : .files(files), field: cell.field, lookup: cell.lookup)
      .onAppear { isShown = true }
      .databasePopover(isPresented: $isShown, title: cell.title, closeIdentifier: DatabaseAccessibilityID.cellFilesDone) {
        #if os(macOS)
          panel
        #else
          panel.modifier(sources).quickLookPreview($preview)
        #endif
      }
      #if os(macOS)
        // A popover on the Mac closes when a file panel takes the keyboard, so the pickers hang on the cell, which stays.
        .modifier(sources)
      #endif
      .onChange(of: isShown) { if !isShown, !isChoosing { cell.exit(.done) } }
      .onChange(of: isChoosing) { if !isChoosing { isShown = true } }
      .onChange(of: cell.value) { _, value in if adding == 0 { files = value.heldFiles } }
  }

  private var isChoosing: Bool { isChoosingFiles || isChoosingPhotos }

  private var sources: FileSources {
    FileSources(isChoosingFiles: $isChoosingFiles, isChoosingPhotos: $isChoosingPhotos, onFiles: add, onPhotos: add) { _ in sayUnreadable() }
  }

  private func sayUnreadable() {
    window.say(LocalizedStringResource("The files could not be read.", table: "Database"), systemImage: "exclamationmark.triangle", intent: .warning)
  }

  private var panel: some View {
    VStack(alignment: .leading, spacing: 0) {
      if files.isEmpty, adding == 0 {
        Text("No files yet", tableName: "Database")
          .foregroundStyle(ShadowColor.textSecondary)
          .frame(maxWidth: .infinity)
          .padding(.vertical, Spacing.space6)
      } else {
        ScrollView {
          VStack(spacing: Spacing.space05) {
            ForEach(Array(files.enumerated()), id: \.element) { index, file in row(file, at: index) }
          }
          .padding(Spacing.space2)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 280)
      }
      if adding > 0 {
        HStack(spacing: Spacing.space2) {
          ProgressView().controlSize(.small)
          Text("Adding…", tableName: "Database").foregroundStyle(ShadowColor.textSecondary)
        }
        .padding(.horizontal, Spacing.space4)
        .padding(.bottom, Spacing.space2)
        .accessibilityElement(children: .combine)
      }
      Divider()
      VStack(spacing: Spacing.space2) {
        source(Text("Choose from Files…", tableName: "Database"), "folder", DatabaseAccessibilityID.cellFilesChoose) { isChoosingFiles = true }
        source(Text("Choose from Photos…", tableName: "Database"), "photo.on.rectangle", DatabaseAccessibilityID.cellFilesPhotos) { isChoosingPhotos = true }
      }
      .padding(Spacing.space3)
    }
    .shadowFont(.body)
    .background(isTargeted ? ShadowColor.accentSoft : .clear)
    .onDrop(of: DroppedFiles.types, isTargeted: $isTargeted) { providers in
      // No sheet stands between a drop and the cell, so words that are dragged are not made into a file.
      guard let dropped = DroppedFiles(providers.filter(ProvidedFile.isFile)) else { return false }
      add(dropped)
      return true
    }
  }

  private func source(_ title: Text, _ symbol: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title: { title }, icon: { Image(systemName: symbol) }).frame(maxWidth: .infinity) }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(identifier)
  }

  private func row(_ file: FileReference, at index: Int) -> some View {
    HStack(spacing: Spacing.space2) {
      Button {
        open(file)
      } label: {
        HStack(spacing: Spacing.space2) {
          if FileIntake.isPicture(file) {
            FileChip(file: file, side: Spacing.space8).accessibilityHidden(true)
          } else {
            Image(systemName: FileIntake.symbol(for: file)).foregroundStyle(ShadowColor.textSecondary).frame(width: Spacing.space8, height: Spacing.space8)
          }
          VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: file.name).lineLimit(1).truncationMode(.middle)
            Text(verbatim: Int64(file.bytes).formatted(.byteCount(style: .file))).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(DatabaseAccessibilityID.cellFile(RowKey.make(file.blob.description)))
      Menu {
        Group {
          // Several rows each have files of their own around this one.
          if cell.rows.count == 1 {
            Button {
              move(file, by: -1)
            } label: {
              Label(title: { Text("Move Up", tableName: "Database") }, icon: { Image(systemName: "arrow.up") })
            }
            .disabled(index == 0)
            .accessibilityIdentifier(DatabaseAccessibilityID.cellFileUp)
            Button {
              move(file, by: 1)
            } label: {
              Label(title: { Text("Move Down", tableName: "Database") }, icon: { Image(systemName: "arrow.down") })
            }
            .disabled(index == files.count - 1)
            .accessibilityIdentifier(DatabaseAccessibilityID.cellFileDown)
          }
          Button(role: .destructive) {
            change { $0.filter { $0 != file } }
          } label: {
            Label(title: { Text("Remove", tableName: "Database") }, icon: { Image(systemName: "minus.circle") })
          }
          .accessibilityIdentifier(DatabaseAccessibilityID.cellFileRemove)
        }
        .shadowMenuContent()
      } label: {
        DatabaseMoreLabel(title: Text("Options for \(file.name)", tableName: "Database"))
      }
      .databaseMenu()
      .accessibilityIdentifier(DatabaseAccessibilityID.cellFileMenu(RowKey.make(file.blob.description)))
    }
  }

  private func open(_ file: FileReference) {
    window.perform {
      let url = try await services.attachments.namedCopy(of: file)
      #if os(macOS)
        NSWorkspace.shared.open(url)
      #else
        preview = url
      #endif
    }
  }

  private func move(_ file: FileReference, by step: Int) {
    change { files in
      var files = files
      guard let index = files.firstIndex(of: file), files.indices.contains(index + step) else { return files }
      files.swapAt(index, index + step)
      return files
    }
  }

  /// Made here at once, and in each row to the files that it holds.
  private func change(_ change: @escaping @Sendable ([FileReference]) -> [FileReference]) {
    files = change(files)
    let (property, rows) = (property, cell.rows)
    cell.apply { writes in try await writes.editFiles(of: property, in: rows, change) }
  }

  private func add(_ urls: [URL]) {
    take(urls.count) { workspace in
      var added = [FileReference]()
      for url in urls { added.append(try await FileIntake.add(url, to: workspace)) }
      return added
    }
  }

  private func add(_ dropped: DroppedFiles) {
    take(dropped.count) { workspace in
      do {
        return try await FileIntake.add(dropped, to: workspace)
      } catch is CocoaError {
        sayUnreadable()
        return []
      }
    }
  }

  private func add(_ photos: [PhotosPickerItem]) {
    take(photos.count) { workspace in
      var added = [FileReference]()
      for photo in photos { if let file = try await FileIntake.add(photo, to: workspace) { added.append(file) } }
      return added
    }
  }

  /// The files are appended to what the cell holds when they have been read, not to what it held when they were chosen.
  private func take(_ count: Int, _ read: @escaping @MainActor (FolioWorkspace) async throws -> [FileReference]) {
    guard count > 0 else { return }
    adding += count
    let (cell, property, turn) = (cell, property, window.steps.turn)
    window.perform(DatabaseErrors.headline) {
      defer { adding -= count }
      let added = try await read(cell.changes.workspace)
      guard !added.isEmpty else { return }
      files += added.filter { !files.contains($0) }
      let patch = try await cell.changes.writes.editFiles(of: property, in: cell.rows) { held in held + added.filter { !held.contains($0) } }
      cell.changes.register(patch, named: LocalizedStringResource("Add Files", table: "Database"), since: turn)
    }
  }
}
