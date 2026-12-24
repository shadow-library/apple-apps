import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What a layout shows in place of rows when there are none: a first row to add, or the way out of a search or filter that hides them all.
struct LayoutEmptyState: View {
  let model: DatabaseModel
  let snapshot: DatabaseSnapshot

  private var actions: LayoutActions { LayoutActions(model) }

  var body: some View {
    Group {
      switch actions.hiding(snapshot) {
      case .search:
        ShadowContentUnavailable(
          Text("No rows match your search", tableName: "DatabaseLayouts"), kind: .noResults,
          message: Text("Try other words, or look in all rows.", tableName: "DatabaseLayouts"), identifier: DatabaseLayoutsAccessibilityID.emptySearch
        ) {
          Button {
            actions.clearSearch()
          } label: {
            Text("Clear Search", tableName: "DatabaseLayouts")
          }
          .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.emptyClearSearch)
        }
      case .filter:
        ShadowContentUnavailable(
          Text("No rows match the filters", tableName: "DatabaseLayouts"), kind: .noResults, systemImage: "line.3.horizontal.decrease",
          message: Text("\(snapshot.totalRows) rows are hidden.", tableName: "DatabaseLayouts"), identifier: DatabaseLayoutsAccessibilityID.emptyFilter
        ) {
          Button {
            actions.clearFilters()
          } label: {
            Text("Clear Filters", tableName: "DatabaseLayouts")
          }
          .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.emptyClearFilters)
          newRow
        }
      case nil:
        ShadowContentUnavailable(
          Text("No rows yet", tableName: "DatabaseLayouts"), systemImage: "tray", message: Text("Each row is a page of its own.", tableName: "DatabaseLayouts"),
          identifier: DatabaseLayoutsAccessibilityID.empty
        ) { newRow }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var newRow: some View {
    Button {
      model.addRow()
    } label: {
      Text("New Row", tableName: "DatabaseLayouts")
    }
    .accessibilityIdentifier(DatabaseLayoutsAccessibilityID.emptyNewRow)
  }
}

/// Inside the text of a page a layout is as high as its rows need, up to a limit beyond which it scrolls by itself; on a page of its own it fills what there is.
struct LayoutExtent: ViewModifier {
  let style: DatabaseStyle
  let height: CGFloat

  func body(content: Content) -> some View {
    switch style {
    case .page: content.frame(maxWidth: .infinity, maxHeight: .infinity)
    case .inline: content.frame(height: min(max(height, Self.least), Self.most)).scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
    }
  }

  static let least: CGFloat = 120
  static let most: CGFloat = 480
}

/// A row's icon and title on one line. An untitled row says so quietly.
struct LayoutRowTitle: View {
  let row: DatabaseRow
  var style = ShadowTextStyle.body
  var lines: Int? = 1

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space1) {
      if let icon = row.icon {
        PageIconView(icon: icon, variant: .page, side: 16).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
      }
      Text(verbatim: LayoutWords.title(of: row))
        .shadowFont(style)
        .foregroundStyle(row.title.isEmpty ? ShadowColor.textTertiary : ShadowColor.textPrimary)
        .lineLimit(lines)
        .multilineTextAlignment(.leading)
    }
  }
}

/// A group's name in its own color, or in plain words where it has none.
struct LayoutGroupTitle: View {
  let title: String
  let color: FolioColor?
  let hasColor: Bool

  init(_ group: RowGroup.Key, in snapshot: DatabaseSnapshot, _ text: ValueText) {
    title = LayoutWords.title(of: group, in: snapshot, text)
    color = snapshot.color(of: group)
    hasColor =
      switch group {
      case .option, .tag: true
      default: false
      }
  }

  var body: some View {
    if hasColor {
      ColorChip(title: title, color: color)
    } else {
      Text(verbatim: title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
    }
  }
}

/// Selected rows are marked the same way in every layout.
struct SelectionMark: View {
  let isSelected: Bool

  var body: some View {
    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
      .foregroundStyle(isSelected ? ShadowColor.accent : ShadowColor.borderControl)
      .imageScale(.medium)
      .accessibilityHidden(true)
  }
}
