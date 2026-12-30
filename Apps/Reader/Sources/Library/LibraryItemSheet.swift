import ReaderCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct LibraryItemOptions: Identifiable {
  let item: LibraryEntry

  var id: NovelID { item.work.novel }
}

struct LibraryItemSheet: View {
  let showDetails: () -> Void
  private let opened: LibraryEntry
  @State private var model: NovelPageModel
  @State private var managingShelves = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(options: LibraryItemOptions, context: LibraryContext, showDetails: @escaping () -> Void) {
    self.showDetails = showDetails
    opened = options.item
    _model = State(initialValue: NovelPageModel(novel: options.id, context: context))
  }

  private var item: LibraryEntry { model.item ?? opened }

  private var size: Text? {
    guard let content = model.content.value ?? nil else { return nil }
    return Text(verbatim: StorageText.bytes(content.bytes))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      header
      tiles
      ShadowGroupedSection {
        NovelFollowToggle(item: item, model: model, identifier: LibraryAccessibilityID.optionsFollow)
        Divider()
        shelves
      }
      ShadowGroupedSection {
        if item.isOnDevice {
          Button {
            model.removingDownload = item
          } label: {
            ShadowListRow(title: Text("Remove Download", tableName: "Library"), value: size, role: .destructive)
          }
          .buttonStyle(.shadowRow)
          .accessibilityIdentifier(LibraryAccessibilityID.optionsRemoveDownload)
        }
        Button {
          model.removing = item
        } label: {
          ShadowListRow(title: Text("Remove from Library", tableName: "Library"), role: .destructive)
        }
        .buttonStyle(.shadowRow)
        .accessibilityIdentifier(LibraryAccessibilityID.optionsRemove)
      }
    }
    .padding(.vertical, Spacing.space5)
    .padding(.horizontal, Spacing.space4)
    .shadowFittedDetents()
    #if os(macOS)
      .frame(width: 420, height: 440)
    #endif
    .task { await model.observe() }
    .onChange(of: model.isMissing) { _, isMissing in if isMissing { dismiss() } }
    .removesFromLibrary($model.removing) { _ in await model.remove() }
    .removesDownload($model.removingDownload) { await model.removeDownload() }
    .libraryFailureAlert($model.failure)
    .sheet(isPresented: $managingShelves) { ManageShelvesSheet(library: model.context.library) }
  }

  private var header: some View {
    HStack(alignment: .top, spacing: Spacing.space3) {
      CoverView(request: CoverRequest(item: item), cornerRadius: Radius.sm).frame(width: 48)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: item.work.title)
          .shadowFont(.headline)
          .foregroundStyle(ShadowColor.textPrimary)
          .accessibilityAddTraits(.isHeader)
        LibraryText.byline(of: item).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      Button(role: .cancel) {
        dismiss()
      } label: {
        Label {
          Text("Close", tableName: "Library")
        } icon: {
          Image(systemName: "xmark.circle.fill")
        }
        .labelStyle(.iconOnly)
        .shadowFont(.title2)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget, alignment: .topTrailing)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.cancelAction)
      .accessibilityIdentifier(LibraryAccessibilityID.optionsClose)
    }
  }

  private var tiles: some View {
    let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.space3)) : AnyLayout(HStackLayout(spacing: Spacing.space3))
    return layout {
      tile(Text("Book Details", tableName: "Library"), systemImage: "book.closed", identifier: LibraryAccessibilityID.optionsDetails) {
        dismiss()
        showDetails()
      }
      if item.status?.known == .finished {
        tile(Text("Mark as Reading", tableName: "Library"), systemImage: "book", identifier: LibraryAccessibilityID.optionsReading) {
          Task { await model.setStatus(.reading) }
        }
      } else {
        tile(Text("Mark as Finished", tableName: "Library"), systemImage: "checkmark.circle", identifier: LibraryAccessibilityID.optionsFinish) {
          Task { await model.setStatus(.finished) }
        }
      }
    }
  }

  private func tile(_ title: Text, systemImage: String, identifier: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: Spacing.space2) {
        Image(systemName: systemImage).shadowFont(.title3).foregroundStyle(ShadowColor.accentText).accessibilityHidden(true)
        title.shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).multilineTextAlignment(.center)
      }
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(.shadowCard)
    .accessibilityIdentifier(identifier)
  }

  private var shelves: some View {
    let all = model.shelves.state.value?.shelves ?? []
    let names = all.filter { item.shelves.contains($0.shelf.id) }.map(\.shelf.name)
    return Menu {
      Group {
        ForEach(all, id: \.shelf.id) { summary in
          ShadowMenuChoice(isSelected: item.shelves.contains(summary.shelf.id), identifier: LibraryAccessibilityID.optionsShelf(summary.shelf.id)) {
            Task { await model.toggle(summary.shelf.id) }
          } title: {
            Text(verbatim: summary.shelf.name)
          }
        }
        if !all.isEmpty { Divider() }
        Button {
          managingShelves = true
        } label: {
          Text("Manage Shelves", tableName: "Library")
        }
        .accessibilityIdentifier(LibraryAccessibilityID.optionsManageShelves)
      }
      .shadowMenuContent()
    } label: {
      ShadowListRow(
        title: Text("Shelves", tableName: "Library"), value: names.isEmpty ? Text("None", tableName: "Library") : Text(verbatim: names.formatted(.list(type: .and))),
        accessory: .chevron)
    }
    .buttonStyle(.shadowRow)
    .accessibilityIdentifier(LibraryAccessibilityID.optionsShelves)
  }
}
