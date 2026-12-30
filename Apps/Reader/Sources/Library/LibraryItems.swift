import ReaderCore
import ShadowDesignSystem
import SwiftUI

struct LibraryItems: View {
  let items: [LibraryEntry]
  let layout: LibraryLayout
  let shelves: [ShelfSummary]
  let model: LibraryModel
  let open: (LibraryEntry) -> Void
  let showDetails: (NovelID) -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    switch layout {
    case .grid:
      LazyVGrid(columns: [GridItem(.adaptive(minimum: columnMinimum, maximum: columnMinimum * 1.6), spacing: Spacing.space4, alignment: .top)], spacing: Spacing.space5) {
        ForEach(items, id: \.work.novel) { item in
          Button {
            open(item)
          } label: {
            LibraryGridCell(item: item, isLastRead: isLastRead(item))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(LibraryText.accessibilityLabel(of: item, isLastRead: isLastRead(item)))
          .accessibilityIdentifier(LibraryAccessibilityID.gridRow(item.work.novel))
          .contextMenu { menu(for: item) }
          .overlay(alignment: Alignment(horizontal: .trailing, vertical: .libraryPlace)) { optionsButton(for: item, alignment: .trailing) }
        }
      }
    case .list:
      ShadowGroupedSection {
        ForEach(items, id: \.work.novel) { item in
          HStack(spacing: 0) {
            Button {
              open(item)
            } label: {
              LibraryListRow(item: item, isLastRead: isLastRead(item))
            }
            .buttonStyle(.shadowRow)
            .accessibilityLabel(LibraryText.accessibilityLabel(of: item, isLastRead: isLastRead(item)))
            .accessibilityIdentifier(LibraryAccessibilityID.listRow(item.work.novel))
            optionsButton(for: item, alignment: .center).padding(.trailing, Spacing.space1)
          }
          .contextMenu { menu(for: item) }
          if item.work.novel != items.last?.work.novel { Divider() }
        }
      }
    }
  }

  private func isLastRead(_ item: LibraryEntry) -> Bool { item.work.novel == model.lastRead }

  private func menu(for item: LibraryEntry) -> some View {
    LibraryItemMenu(
      item: item, shelves: shelves, showDetails: { showDetails(item.work.novel) }, setStatus: { await model.setStatus($0, of: item) },
      toggle: { await model.toggle($0, for: item) }, remove: { model.removing = item })
  }

  private func optionsButton(for item: LibraryEntry, alignment: Alignment) -> some View {
    Button {
      model.options = LibraryItemOptions(item: item)
    } label: {
      Image(systemName: "ellipsis")
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        .frame(width: ShadowMetrics.tapTarget, height: ShadowMetrics.tapTarget, alignment: alignment)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityLabel(Text("Options for \(item.work.title)", tableName: "Library"))
    .accessibilityIdentifier(LibraryAccessibilityID.options(item.work.novel))
  }

  private var columnMinimum: CGFloat { dynamicTypeSize.isAccessibilitySize ? 200 : 96 }
}

extension VerticalAlignment {
  private enum LibraryPlace: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
  }

  /// Centres a cover's options button on the line that tells how far its novel was read.
  fileprivate static let libraryPlace = VerticalAlignment(LibraryPlace.self)
}

private struct LibraryGridCell: View {
  let item: LibraryEntry
  let isLastRead: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      CoverView(request: CoverRequest(item: item), badges: CoverBadges(item: item))
        .overlay(alignment: .bottomLeading) { if isLastRead { LastReadLabel().padding(Spacing.space1) } }
      Text(verbatim: item.work.title)
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textPrimary)
        .lineLimit(2, reservesSpace: true)
        .multilineTextAlignment(.leading)
      LibraryText.shortPlace(of: item)
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.trailing, Spacing.space6)
        .alignmentGuide(.libraryPlace) { $0[VerticalAlignment.center] }
      ProgressView(value: item.bookFraction ?? 0).progressViewStyle(.shadowLinear).opacity(item.bookFraction == nil ? 0 : 1)
    }
    .contentShape(Rectangle())
  }
}

private struct LastReadLabel: View {
  var body: some View {
    Text("Last read", tableName: "Library")
      .shadowFont(.caption2)
      .fontWeight(.semibold)
      .foregroundStyle(ShadowColor.textPrimary)
      .padding(.horizontal, Spacing.space2)
      .padding(.vertical, Spacing.space1)
      .background(ShadowColor.surfaceCard, in: Capsule())
      .dynamicTypeSize(...DynamicTypeSize.large)
  }
}

private struct LibraryListRow: View {
  let item: LibraryEntry
  let isLastRead: Bool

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
          if isLastRead { Text("Last read", tableName: "Library").foregroundStyle(ShadowColor.accentText) }
        }
        .shadowFont(.caption)
        .foregroundStyle(ShadowColor.textTertiary)
      }
      Spacer(minLength: 0)
    }
    .padding(.leading, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(minHeight: ShadowMetrics.tapTarget)
    .contentShape(Rectangle())
  }
}

struct LibraryItemMenu: View {
  let item: LibraryEntry
  let shelves: [ShelfSummary]
  var showDetails: (() -> Void)?
  let setStatus: (LibraryStatus) async -> Void
  let toggle: (UUID) async -> Void
  var removeDownload: (() -> Void)?
  let remove: () -> Void

  var body: some View {
    Group { content }.shadowMenuContent()
  }

  @ViewBuilder
  private var content: some View {
    if let showDetails {
      Button(action: showDetails) {
        Label {
          Text("Book Details", tableName: "Library")
        } icon: {
          Image(systemName: "book.closed")
        }
      }
      .accessibilityIdentifier(LibraryAccessibilityID.menuDetails)
    }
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
