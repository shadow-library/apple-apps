import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct LibraryItems: View {
  let items: [LibraryEntry]
  let layout: LibraryLayout
  let shelves: [ShelfSummary]
  let model: LibraryModel
  let navigate: (LibraryRoute) -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    switch layout {
    case .grid:
      LazyVGrid(columns: [GridItem(.adaptive(minimum: columnMinimum, maximum: columnMinimum * 1.6), spacing: Spacing.space4, alignment: .top)], spacing: Spacing.space5) {
        ForEach(items, id: \.work.novel) { item in
          Button {
            navigate(.novel(item.work.novel))
          } label: {
            LibraryGridCell(item: item)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(LibraryText.accessibilityLabel(of: item))
          .accessibilityIdentifier(LibraryAccessibilityID.gridRow(item.work.novel))
          .contextMenu { menu(for: item) }
        }
      }
    case .list:
      ShadowGroupedSection {
        ForEach(items, id: \.work.novel) { item in
          Button {
            navigate(.novel(item.work.novel))
          } label: {
            LibraryListRow(item: item)
          }
          .buttonStyle(.shadowRow)
          .accessibilityLabel(LibraryText.accessibilityLabel(of: item))
          .accessibilityIdentifier(LibraryAccessibilityID.listRow(item.work.novel))
          .contextMenu { menu(for: item) }
          if item.work.novel != items.last?.work.novel { Divider() }
        }
      }
    }
  }

  private func menu(for item: LibraryEntry) -> some View {
    LibraryItemMenu(
      item: item, shelves: shelves, setStatus: { await model.setStatus($0, of: item) }, toggle: { await model.toggle($0, for: item) }, remove: { model.removing = item })
  }

  private var columnMinimum: CGFloat { dynamicTypeSize.isAccessibilitySize ? 200 : 96 }
}

private struct LibraryGridCell: View {
  let item: LibraryEntry

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      CoverView(request: CoverRequest(item: item), badges: CoverBadges(item: item))
      Text(verbatim: item.work.title)
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textPrimary)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
      LibraryText.place(of: item)
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .lineLimit(1)
      if let fraction = item.bookFraction {
        ProgressView(value: fraction).progressViewStyle(.shadowLinear)
      }
    }
    .contentShape(Rectangle())
  }
}

private struct LibraryListRow: View {
  let item: LibraryEntry

  var body: some View {
    HStack(spacing: Spacing.space3) {
      CoverView(request: CoverRequest(item: item), badges: CoverBadges(item: item), cornerRadius: Radius.sm).frame(width: 44)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: item.work.title)
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPrimary)
          .lineLimit(2)
        if let author = item.work.author {
          Text(verbatim: author).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1)
        }
        HStack(spacing: Spacing.space2) {
          LibraryText.place(of: item)
          if let fraction = item.bookFraction { Text(verbatim: LibraryText.percent(fraction)) }
        }
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textTertiary)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.forward")
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textTertiary)
    }
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(minHeight: ShadowMetrics.tapTarget)
    .contentShape(Rectangle())
  }
}

struct LibraryItemMenu: View {
  let item: LibraryEntry
  let shelves: [ShelfSummary]
  let setStatus: (LibraryStatus) async -> Void
  let toggle: (UUID) async -> Void
  var removeDownload: (() -> Void)?
  let remove: () -> Void

  var body: some View {
    Group { content }.shadowMenuContent()
  }

  @ViewBuilder
  private var content: some View {
    if item.status?.known == .finished {
      Button {
        Task { await setStatus(.reading) }
      } label: {
        Label {
          Text("Mark as Reading", tableName: "Library")
        } icon: {
          Image(systemName: "book")
        }
      }
      .accessibilityIdentifier(LibraryAccessibilityID.menuReading)
    } else {
      Button {
        Task { await setStatus(.finished) }
      } label: {
        Label {
          Text("Mark as Finished", tableName: "Library")
        } icon: {
          Image(systemName: "checkmark.circle")
        }
      }
      .accessibilityIdentifier(LibraryAccessibilityID.menuFinish)
    }
    if !shelves.isEmpty {
      Menu {
        ForEach(shelves, id: \.shelf.id) { summary in
          ShadowMenuChoice(isSelected: item.shelves.contains(summary.shelf.id), identifier: LibraryAccessibilityID.menuShelf(summary.shelf.id)) {
            Task { await toggle(summary.shelf.id) }
          } title: {
            Text(verbatim: summary.shelf.name)
          }
        }
      } label: {
        Label {
          Text("Shelves", tableName: "Library")
        } icon: {
          Image(systemName: "books.vertical")
        }
      }
      .accessibilityIdentifier(LibraryAccessibilityID.menuShelves)
    }
    Divider()
    if let removeDownload {
      Button(role: .destructive, action: removeDownload) {
        Label {
          Text("Remove Download", tableName: "Library")
        } icon: {
          Image(systemName: "xmark.circle")
        }
      }
      .accessibilityIdentifier(LibraryAccessibilityID.menuRemoveDownload)
    }
    Button(role: .destructive, action: remove) {
      Label {
        Text("Remove from Library", tableName: "Library")
      } icon: {
        Image(systemName: "trash")
      }
    }
    .accessibilityIdentifier(LibraryAccessibilityID.menuRemove)
  }
}
