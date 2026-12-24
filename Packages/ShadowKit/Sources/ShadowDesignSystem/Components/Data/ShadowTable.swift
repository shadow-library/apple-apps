import SwiftUI

nonisolated public enum ShadowTableLayout: Hashable, Sendable {
  case grid
  case list

  public init(horizontalSizeClass: UserInterfaceSizeClass?, isAccessibilitySize: Bool = false) {
    self = horizontalSizeClass == .compact || isAccessibilitySize ? .list : .grid
  }

  /// A touch table never scrolls sideways, so beside a sidebar its columns are cut off at both edges once they no longer fit.
  public init(horizontalSizeClass: UserInterfaceSizeClass?, isAccessibilitySize: Bool, width: CGFloat?, density: ShadowDensity = .current) {
    let isNarrow = density == .touch && (width ?? .infinity) < ShadowTableMetrics.minimumGridWidth
    self = isNarrow ? .list : Self(horizontalSizeClass: horizontalSizeClass, isAccessibilitySize: isAccessibilitySize)
  }
}

nonisolated public enum ShadowTableMetrics {
  public static let skeletonRowCount = 5
  static let minimumGridWidth: CGFloat = 560

  static func headerHeight(density: ShadowDensity = .current) -> CGFloat {
    density == .touch ? ShadowMetrics.rowTouch : ShadowMetrics.rowMac
  }

  static func alternatesRows(density: ShadowDensity = .current) -> Bool {
    density == .compact
  }

  public static func skeletonRows(_ requested: Int) -> Int {
    min(max(requested, 1), 12)
  }
}

nonisolated public struct ShadowTableSortOption<Value> {
  public let title: Text
  public let comparator: KeyPathComparator<Value>

  public init(_ title: Text, comparator: KeyPathComparator<Value>) {
    self.title = title
    self.comparator = comparator
  }
}

nonisolated public struct ShadowTableCompactSort<Value> {
  public let title: Text
  public let options: [ShadowTableSortOption<Value>]

  public init(_ title: Text, options: [ShadowTableSortOption<Value>]) {
    self.title = title
    self.options = options
  }

  public static func selecting(_ option: KeyPathComparator<Value>, from current: [KeyPathComparator<Value>]) -> [KeyPathComparator<Value>] {
    guard var first = current.first, first.keyPath == option.keyPath else { return [option] }
    first.order = first.order == .forward ? .reverse : .forward
    return [first]
  }

  public static func isActive(_ option: KeyPathComparator<Value>, in current: [KeyPathComparator<Value>]) -> Bool {
    current.first?.keyPath == option.keyPath
  }
}

/// Rows are displayed in the order given, so sort them with `sorted(using: sortOrder)` before passing them in.
/// While `isLoading`, the rows passed in are drawn redacted as placeholders in the table's own columns, so the skeleton follows the
/// headers; pass placeholder rows for that, or none for generic skeleton bars shaped by `skeletonColumns`.
/// Mac selection uses the system accent; selection-row applies to custom lists.
/// Finish each column's cell with `.shadowTableCell(row:)` so every selected row's labels and badges invert on the iPad accent band.
/// The list form selects only in edit mode, so it carries its own `EditButton` and opens in edit mode when rows are already selected.
/// Apply `.contextMenu(forSelectionType:menu:primaryAction:)` to the table for the context menu and the double-click, Return or tap action.
public struct ShadowTable<Value: Identifiable, Columns: TableColumnContent, Compact: View, Empty: View>: View
where Columns.TableRowValue == Value, Columns.TableColumnSortComparator == KeyPathComparator<Value> {
  private let rows: [Value]
  private let selection: Binding<Set<Value.ID>>
  private let sortOrder: Binding<[KeyPathComparator<Value>]>
  private let isLoading: Bool
  private let loadingLabel: LocalizedStringKey?
  private let skeletonColumns: [CGFloat]
  private let compactSort: ShadowTableCompactSort<Value>?
  private let columns: Columns
  private let compact: (Value) -> Compact
  private let empty: Empty

  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var width: CGFloat?
  #if !os(macOS)
    @State private var editMode: EditMode
    @State private var hasOpened = false
  #endif

  public init(
    _ rows: [Value],
    selection: Binding<Set<Value.ID>>,
    sortOrder: Binding<[KeyPathComparator<Value>]>,
    isLoading: Bool = false,
    loadingLabel: LocalizedStringKey? = nil,
    skeletonColumns: [CGFloat] = [0.4, 0.2, 0.15, 0.15],
    compactSort: ShadowTableCompactSort<Value>? = nil,
    @TableColumnBuilder<Value, KeyPathComparator<Value>> columns: () -> Columns,
    @ViewBuilder compact: @escaping (Value) -> Compact,
    @ViewBuilder empty: () -> Empty
  ) {
    self.rows = rows
    self.selection = selection
    self.sortOrder = sortOrder
    self.isLoading = isLoading
    self.loadingLabel = loadingLabel
    self.skeletonColumns = skeletonColumns
    self.compactSort = compactSort
    self.columns = columns()
    self.compact = compact
    self.empty = empty()
    #if !os(macOS)
      _editMode = State(initialValue: selection.wrappedValue.isEmpty ? .inactive : .active)
    #endif
  }

  #if !os(macOS)
    // A navigation container clears the selection of every list on a page while it opens.
    private var listSelection: Binding<Set<Value.ID>> {
      Binding {
        selection.wrappedValue
      } set: {
        if hasOpened { selection.wrappedValue = $0 }
      }
    }
  #else
    private var listSelection: Binding<Set<Value.ID>> { selection }
  #endif

  private var layout: ShadowTableLayout {
    ShadowTableLayout(horizontalSizeClass: horizontalSizeClass, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, width: width)
  }

  public var body: some View {
    content
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: {
        width = $0
      }
      .environment(\.defaultMinListRowHeight, ShadowMetrics.rowHeight)
      .environment(\.shadowMaterialLayer, .content)
      .background(ShadowColor.surfaceCard)
  }

  @ViewBuilder
  private var content: some View {
    switch layout {
    case .grid:
      Table(isLoading ? [] : rows, selection: selection, sortOrder: sortOrder) { columns }
        .tableStyle(.inset)
        .modifier(ShadowTableBackdrop(isEmpty: rows.isEmpty || isLoading))
        .scrollContentBackground(.hidden)
        .modifier(ShadowTableSelectionTracking(selection: selection))
        .overlay {
          Group {
            if isLoading && rows.isEmpty {
              ShadowTableSkeleton(columns: skeletonColumns, label: loadingLabel)
            } else if isLoading {
              Table(rows, selection: .constant([]), sortOrder: .constant(sortOrder.wrappedValue)) { columns }
                .tableStyle(.inset)
                .tableColumnHeaders(.hidden)
                .modifier(ShadowTableBackdrop(isEmpty: false))
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)
                .modifier(ShadowTablePlaceholder(label: loadingLabel))
            } else if rows.isEmpty {
              empty
            }
          }
          .padding(.top, ShadowTableMetrics.headerHeight())
        }
        .environment(\.shadowSelectionIsAccentBand, true)
    case .list:
      Group {
        if isLoading && rows.isEmpty {
          ShadowTableSkeleton(columns: skeletonColumns, isList: true, label: loadingLabel)
        } else if isLoading {
          List(rows) { row in compact(row) }
            .shadowListStyle(.plain)
            .scrollDisabled(true)
            .modifier(ShadowTablePlaceholder(label: loadingLabel))
        } else {
          List(rows, selection: listSelection) { row in compact(row) }
            .shadowListStyle(.plain)
        }
      }
      .contentMargins(.top, 0, for: .scrollContent)
      .safeAreaInset(edge: .top, spacing: 0) {
        ShadowTableListBar(sort: compactSort, sortOrder: sortOrder, showsEdit: !rows.isEmpty).disabled(isLoading)
      }
      #if !os(macOS)
        .environment(\.editMode, $editMode)
        .task { hasOpened = true }
      #endif
      .overlay {
        if rows.isEmpty && !isLoading { empty }
      }
    }
  }
}

private struct ShadowTableListBar<Value>: View {
  let sort: ShadowTableCompactSort<Value>?
  let sortOrder: Binding<[KeyPathComparator<Value>]>
  let showsEdit: Bool

  private var hasEdit: Bool { showsEdit && ShadowDensity.current == .touch }

  var body: some View {
    if sort != nil || hasEdit {
      HStack {
        #if !os(macOS)
          if hasEdit { EditButton() }
        #endif
        Spacer()
        if let sort { ShadowTableSortMenu(sort: sort, sortOrder: sortOrder) }
      }
      .buttonStyle(.shadowPlain)
      .controlSize(.small)
      .padding(.horizontal, ShadowListMetrics().horizontalPadding)
      .padding(.vertical, Spacing.space1)
      .background(ShadowColor.surfaceCard)
    }
  }
}

private struct ShadowTableSortMenu<Value>: View {
  let sort: ShadowTableCompactSort<Value>
  let sortOrder: Binding<[KeyPathComparator<Value>]>

  var body: some View {
    Menu {
      ForEach(sort.options.indices, id: \.self) { index in
        let option = sort.options[index]
        let isActive = ShadowTableCompactSort.isActive(option.comparator, in: sortOrder.wrappedValue)
        Button {
          sortOrder.wrappedValue = ShadowTableCompactSort.selecting(option.comparator, from: sortOrder.wrappedValue)
        } label: {
          if isActive {
            Label {
              option.title
            } icon: {
              Image(systemName: sortOrder.wrappedValue.first?.order == .forward ? "chevron.up" : "chevron.down")
            }
          } else {
            option.title
          }
        }
      }
    } label: {
      Label {
        sort.title
      } icon: {
        Image(systemName: "arrow.up.arrow.down")
      }
      .shadowFont(.subheadline)
    }
  }
}

extension ShadowTable where Empty == EmptyView {
  public init(
    _ rows: [Value],
    selection: Binding<Set<Value.ID>>,
    sortOrder: Binding<[KeyPathComparator<Value>]>,
    isLoading: Bool = false,
    loadingLabel: LocalizedStringKey? = nil,
    skeletonColumns: [CGFloat] = [0.4, 0.2, 0.15, 0.15],
    compactSort: ShadowTableCompactSort<Value>? = nil,
    @TableColumnBuilder<Value, KeyPathComparator<Value>> columns: () -> Columns,
    @ViewBuilder compact: @escaping (Value) -> Compact
  ) {
    self.init(
      rows, selection: selection, sortOrder: sortOrder, isLoading: isLoading, loadingLabel: loadingLabel, skeletonColumns: skeletonColumns, compactSort: compactSort,
      columns: columns, compact: compact
    ) {
      EmptyView()
    }
  }
}

public struct ShadowTableSkeleton: View {
  private let columns: [CGFloat]
  private let isList: Bool
  private let rows: Int
  private let label: LocalizedStringKey?

  @ScaledMetric(relativeTo: .body) private var rowHeight = ShadowMetrics.rowHeight

  public init(columns: [CGFloat], isList: Bool = false, rows: Int = ShadowTableMetrics.skeletonRowCount, label: LocalizedStringKey? = nil) {
    self.columns = columns.isEmpty ? [1] : columns.map { min(max($0, 0.05), 1) }
    self.isList = isList
    self.rows = ShadowTableMetrics.skeletonRows(rows)
    self.label = label
  }

  public var body: some View {
    Group {
      if isList {
        List(0..<rows, id: \.self) { index in
          ShadowTableSkeletonListRow()
            .listRowSeparator(index == rows - 1 ? .hidden : .automatic, edges: .bottom)
        }
        .shadowListStyle(.plain)
        .scrollDisabled(true)
      } else {
        VStack(spacing: 0) {
          ForEach(0..<rows, id: \.self) { index in
            gridRow
              .frame(minHeight: rowHeight)
              .background(ShadowTableMetrics.alternatesRows() && !index.isMultiple(of: 2) ? ShadowColor.surfaceWell : Color.clear)
          }
          Spacer(minLength: 0)
        }
      }
    }
    .modifier(ShadowTableLoadingAccessibility(label: label))
  }

  private var gridRow: some View {
    GeometryReader { proxy in
      let gap = Spacing.space3
      let available = proxy.size.width - gap * CGFloat(columns.count + 1)
      let total = columns.reduce(0, +)
      HStack(spacing: gap) {
        ForEach(Array(columns.enumerated()), id: \.offset) { _, fraction in
          ShadowSkeletonLine().frame(width: max(0, available * fraction / total))
        }
      }
      .padding(.horizontal, gap)
      .frame(maxHeight: .infinity)
    }
  }
}

private struct ShadowTableSkeletonListRow: View {
  var body: some View {
    ShadowListRow(
      title: Text(verbatim: String(repeating: "0", count: 14)),
      subtitle: Text(verbatim: String(repeating: "0", count: 22)),
      trailing: ShadowBadge(LocalizedStringKey(String(repeating: "0", count: 9)), systemImage: "circle")
        .hidden()
        .overlay { Capsule().fill(ShadowColor.fillTrack) }
    )
    .redacted(reason: .placeholder)
  }
}

private struct ShadowTableLoadingAccessibility: ViewModifier {
  let label: LocalizedStringKey?

  func body(content: Content) -> some View {
    content
      .allowsHitTesting(false)
      .focusable(false)
      .accessibilityHidden(true)
      .overlay {
        if let label { Color.clear.accessibilityElement().accessibilityLabel(Text(label)) }
      }
  }
}

private struct ShadowTablePlaceholder: ViewModifier {
  let label: LocalizedStringKey?

  func body(content: Content) -> some View {
    content
      .redacted(reason: .placeholder)
      .modifier(ShadowTableLoadingAccessibility(label: label))
  }
}

private struct ShadowTableBackdrop: ViewModifier {
  let isEmpty: Bool

  func body(content: Content) -> some View {
    #if os(macOS)
      content.alternatingRowBackgrounds(isEmpty ? .disabled : .enabled)
    #else
      content
    #endif
  }
}
