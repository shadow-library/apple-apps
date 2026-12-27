import FolioCore
import ShadowDesignSystem
import SwiftUI

#if os(macOS)
  import AppKit
#endif

/// The body of a page: every block with its view, the gutter, selection, drag and drop. It scrolls with the page, whose screen puts it below the header in one lazy
/// stack.
struct BlockList: View {
  let model: PageEditorModel
  /// The page view it is in; two windows on one page have one each.
  let view: UUID
  let layout: PageLayout
  @Environment(BlockSurface.self) private var shared: BlockSurface?
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.openURL) private var openURL
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
  @State private var own = BlockSurface()

  var body: some View {
    // A line takes what depends on the tree as values, so a change to the page redraws only the lines it concerns.
    let _ = model.structure
    let isCompact = sizeClass == .compact
    let context = BlockContext(model: model, surface: shared ?? own, view: view, layout: layout, isCompact: isCompact)
    let column = BlockColumn(isCompact: isCompact, isFullWidth: layout.isFullWidth)
    BlockLines(context: context, rows: model.rows, column: column)
      .onAppear {
        guard shared == nil, own.window == nil else { return }
        own.connect(services: services, window: window, openURL: openURL, openWindow: openWindow, opensWindows: supportsMultipleWindows)
      }
    if model.isEditable, !model.rows.isEmpty { InsertLine(context: context, column: column, place: .end) }
  }
}

/// The lines of the page or of one column in it, for the lazy stack around them.
struct BlockLines: View {
  let context: BlockContext
  let rows: [BlockRow]
  let column: BlockColumn

  var body: some View {
    let tree = context.tree
    let first = rows.first?.id
    ForEach(rows) { row in
      BlockLine(
        context: context, row: row, around: BlockSurroundings(of: row, in: tree, isFirst: row.id == first, isCompact: context.isCompact), column: column,
        isOnly: rows.count == 1
      )
      .equatable()
    }
  }
}

/// One line of the page: a block without what is nested in it, in its place, with its handle.
struct BlockLine: View, Equatable {
  let context: BlockContext
  let row: BlockRow
  let around: BlockSurroundings
  let column: BlockColumn
  /// The only line there is says how to begin.
  let isOnly: Bool
  @State private var isHovered = false
  @State private var hasCaret = false
  @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
  @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlRunning

  nonisolated static func == (a: BlockLine, b: BlockLine) -> Bool {
    a.row == b.row && a.around == b.around && a.column == b.column && a.isOnly == b.isOnly && a.context.model === b.context.model && a.context.surface === b.context.surface
      && a.context.view == b.context.view && a.context.layout == b.context.layout && a.context.isCompact == b.context.isCompact
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      if let block = context.model.block(row.id) { line(block) }
    }
    .frame(maxWidth: .infinity)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .modifier(LineDropPlace(context: context, line: LineDrop(context: context, id: row.id, column: column, leading: around.leading), takesWords: !hasText, isRow: isRow))
    #if os(iOS)
      .accessibilityHidden(context.surface.isSelecting && !isRow)
      .overlay { if context.surface.isSelecting, !isRow { SelectCatcher(context: context, id: row.id) } }
    #endif
    .onAppear { context.surface.shown.insert(row.id) }
    .onDisappear { context.surface.shown.remove(row.id) }
  }

  /// Columns, whose blocks are lines of their own on top of this one.
  private var isRow: Bool { context.tree[row.id]?.type == .known(.columns) }
  private var hasText: Bool { context.tree[row.id]?.type.known?.hasText ?? false }

  private func line(_ block: BlockModel) -> some View {
    let isSelected = block.isSelected || around.ancestors.contains { context.model.block($0)?.isSelected ?? false }
    return LineContent(context: context, block: block, row: row, isHollow: around.isHollow, isOnly: isOnly, hasCaret: $hasCaret)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(frameInsets)
      .overlay { if block.isSelected, block.block.type.known?.hidesSelection ?? true { SelectionFrame().padding(frameInsets) } }
      .background { if isSelected { SelectionField().padding(.leading, max(around.leading - Spacing.space1, 0)).padding(.vertical, 1) } }
      .background { LineBands(bands: around.bands) }
      .overlay { DropMark(surface: context.surface, line: row.id) }
      .frame(maxWidth: column.maxWidth)
      .padding(.leading, column.margin)
      .padding(.trailing, column.trailing)
      .overlay(alignment: .topLeading) { if showsHandle(block) { gutter(block.block) } }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier(BlocksAccessibilityID.part(.line, row.id))
  }

  private var frameInsets: EdgeInsets { EdgeInsets(top: around.top, leading: around.leading, bottom: around.bottom, trailing: around.trailing) }

  private func showsHandle(_ block: BlockModel) -> Bool {
    context.isEditable && !context.surface.isSelecting && !(isRow && context.isCompact)
      && (isHovered || hasCaret || block.isSelected || isVoiceOverRunning || isSwitchControlRunning)
  }

  private func gutter(_ block: Block) -> some View {
    let isTouch = ShadowDensity.current == .touch
    let height = isTouch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac
    let first = BlockMeasure.firstLine(of: block, isSmall: context.layout.usesSmallText, isTouch: isTouch) * (isTouch ? scale : 1)
    // Columns leave the place beside the words to the handles of the blocks in the first of them.
    return LineGutter(context: context, id: row.id, name: BlockNames.title(of: block), width: column.gutter, height: height, isOutside: isRow)
      .padding(.leading, column.margin - column.gutter)
      .offset(y: around.top + (first - height) / 2)
  }
}

/// Where a line takes drops: over it, but for columns below, since the lines in them take their own.
private struct LineDropPlace: ViewModifier {
  let context: BlockContext
  let line: LineDrop
  let takesWords: Bool
  let isRow: Bool

  func body(content: Content) -> some View {
    content
      .overlay { if !isRow { LineOverlay(context: context, line: line, takesWords: takesWords) } }
      .background { if isRow { LineOverlay(context: context, line: line, takesWords: true) } }
      #if os(iOS)
        .modifier(ExternalDrop(line: line))
      #endif
  }
}

/// What lies behind the selected blocks.
struct SelectionField: View {
  var body: some View { RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(ShadowColor.accentSoft) }
}

/// Around a selected block that has a surface of its own, which would hide what lies behind it.
struct SelectionFrame: View {
  var body: some View {
    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.accent, lineWidth: 2).allowsHitTesting(false).accessibilityHidden(true)
  }
}

extension BlockType {
  /// Pictures and tables draw a frame of their own, as wide as they are.
  fileprivate var hidesSelection: Bool {
    switch self {
    case .code, .file, .bookmark, .synced, .databaseView: true
    default: false
    }
  }
}

/// The line's stretch of the quotes, callouts and sections it is in.
struct LineBands: View {
  let bands: [BlockSurroundings.Band]

  var body: some View {
    ZStack(alignment: .leading) {
      ForEach(bands.indices, id: \.self) { index in
        let band = bands[index]
        field(band)
          .padding(EdgeInsets(top: band.topInset ?? 0, leading: band.x, bottom: band.bottomInset ?? 0, trailing: band.trailing))
      }
    }
    .accessibilityHidden(true)
  }

  @ViewBuilder
  private func field(_ band: BlockSurroundings.Band) -> some View {
    switch band.kind {
    case .callout: shape(band, Radius.xl).fill(band.color.map { AnyShapeStyle(FolioPalette.tint($0)) } ?? AnyShapeStyle(ShadowColor.surfaceWell))
    case .quote: bar(band, band.color.map { AnyShapeStyle(FolioPalette.hue($0)) } ?? AnyShapeStyle(ShadowColor.borderStrong))
    case .section: bar(band, AnyShapeStyle(ShadowColor.accent))
    }
  }

  private func bar(_ band: BlockSurroundings.Band, _ style: AnyShapeStyle) -> some View {
    shape(band, BlockMeasure.barWidth / 2).fill(style).frame(width: BlockMeasure.barWidth).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func shape(_ band: BlockSurroundings.Band, _ radius: CGFloat) -> UnevenRoundedRectangle {
    let top = band.topInset == nil ? 0 : radius
    let bottom = band.bottomInset == nil ? 0 : radius
    return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
  }
}

/// Where dragged blocks would go, drawn by the line under the pointer.
struct DropMark: View {
  let surface: BlockSurface
  let line: BlockID

  var body: some View {
    if let drop = surface.drop, drop.line == line {
      switch drop.target.edge {
      case .before: across(drop, .top)
      case .after, .inside: across(drop, .bottom)
      case .leading: beside(.leading)
      case .trailing: beside(.trailing)
      }
    }
  }

  private func across(_ drop: DropIndicator, _ edge: Alignment) -> some View {
    HStack(spacing: 0) {
      Circle().strokeBorder(ShadowColor.accent, lineWidth: 2).frame(width: 8, height: 8)
      Capsule().fill(ShadowColor.accent).frame(height: 2)
    }
    .padding(.leading, max(drop.x - 8, 0))
    .offset(y: edge == .top ? -4 : 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func beside(_ edge: Alignment) -> some View {
    Capsule().fill(ShadowColor.accent).frame(width: 3).padding(.vertical, 2)
      .offset(x: edge == .leading ? -6 : 6)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

/// Which view draws a block.
struct LineContent: View {
  let context: BlockContext
  let block: BlockModel
  let row: BlockRow
  let isHollow: Bool
  let isOnly: Bool
  @Binding var hasCaret: Bool

  var body: some View {
    switch block.block.type.known {
    case .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout:
      TextLine(context: context, block: block, row: row, isHollow: isHollow, isOnly: isOnly, hasCaret: $hasCaret)
    case .code: CodeLine(context: context, block: block, hasCaret: $hasCaret)
    case .divider: DividerLine(context: context, block: block)
    case .image: ImageLine(context: context, block: block, hasCaret: $hasCaret)
    case .file: FileLine(context: context, block: block, hasCaret: $hasCaret)
    case .bookmark: BookmarkLine(context: context, block: block)
    case .pageLink: PageLinkLine(context: context, block: block)
    case .table, .tableRow: TableLine(context: context, block: block, hasCaret: $hasCaret)
    case .columns, .column: ColumnsLine(context: context, block: block)
    case .contents: ContentsLine(context: context, block: block)
    case .synced: SyncedLine(context: context, block: block)
    case .conditional: ConditionLine(context: context, block: block, isHollow: isHollow)
    case .databaseView: DatabaseLine(context: context, block: block)
    case nil: UnknownLine(context: context, block: block)
    }
  }
}

/// Selects and opens a block without text. A click selects it, with Shift and Command as anywhere, and a double click opens it; on touch a tap on what is selected
/// already does. Its menu is under the secondary click.
struct ObjectSelection: ViewModifier {
  let context: BlockContext
  let id: BlockID
  var opens = true

  func body(content: Content) -> some View {
    content
      .contentShape(Rectangle())
      .onTapGesture(perform: tap)
      #if os(macOS)
        .simultaneousGesture(TapGesture(count: 2).onEnded { if opens { open() } })
      #endif
      .contextMenu { BlockMenuContent(context: context, id: id).shadowMenuContent() }
  }

  private func open() { context.surface.open(id, in: context.model, view: context.view) }

  private func tap() {
    #if os(macOS)
      let flags = NSEvent.modifierFlags
      context.choose(id, extending: flags.contains(.shift), toggling: flags.contains(.command))
    #else
      if opens, context.model.selection == .blocks([id]) { open() } else { context.choose(id) }
    #endif
  }
}
