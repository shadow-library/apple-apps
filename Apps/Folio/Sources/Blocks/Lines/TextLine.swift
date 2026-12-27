import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The words of a block at one place, wired to the page.
struct BlockWords: View {
  let context: BlockContext
  let block: BlockModel
  let place: TextPlace
  let style: BlockTextStyle
  var label: Text?
  var focused: (Bool) -> Void = { _ in }
  @Environment(EditorCommands.self) private var commands: EditorCommands?
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    BlockTextEditor(
      block: block.id, text: block.block.text(at: place), style: marked, focus: focus, isEditable: context.isEditable, undo: window.steps.textUndo,
      commands: commands?.target(for: context.model, in: context.view), identifier: BlocksAccessibilityID.text(place), label: label
    ) { event in
      switch event {
      case .focused: focused(true)
      case .blurred: focused(false)
      default: break
      }
      context.handle(event, at: place)
    }
  }

  private var marked: BlockTextStyle {
    var marked = style
    marked.matches = block.matches(at: place, in: context.view)
    return marked
  }

  /// Only in the window the owner works in; another one on the same page leaves its caret alone.
  private var focus: BlockTextFocus? {
    guard let caret = block.caret, caret.place == place, caret.view == nil || caret.view == context.view else { return nil }
    return caret.focus
  }
}

extension Block {
  nonisolated func text(at place: TextPlace) -> RichText {
    switch place {
    case .text: text
    case .caption: attributes.caption
    case .cell(_, let column): attributes.cells[column] ?? .empty
    }
  }
}

/// Plain lines, headings, list items, quotes and callouts.
struct TextLine: View {
  let context: BlockContext
  let block: BlockModel
  let row: BlockRow
  let isHollow: Bool
  let isOnly: Bool
  @Binding var hasCaret: Bool

  private var shown: Block { block.block }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      HStack(alignment: .top, spacing: 0) {
        LineMarker(row: row, block: shown, layout: context.layout, level: BlockSurroundings.bulletLevel(of: row.id, in: context.tree), actions: actions)
        BlockWords(context: context, block: block, place: .text(row.id), style: style, label: label) { hasCaret = $0 }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityAddTraits(shown.type.known?.isHeading == true ? .isHeader : [])
      }
      if row.isFoldable, !row.isFolded, isHollow, context.isEditable { addInside }
    }
  }

  private var style: BlockTextStyle { context.style(of: shown, at: .text(row.id), hasCaret: hasCaret || isOnly) }

  /// Plain lines are read as their words alone.
  private var label: Text? { shown.type == .paragraph ? nil : Text(verbatim: BlockNames.title(of: shown)) }

  private var actions: LineMarker.Actions? {
    guard context.isEditable else {
      return LineMarker.Actions(check: nil, fold: { context.model.setFolded(!row.isFolded, row.id) }, icon: nil)
    }
    return LineMarker.Actions(
      check: { context.perform(caret: .stays) { $0.toggleCheck([row.id]) } }, fold: { context.model.setFolded(!row.isFolded, row.id) },
      icon: { context.surface.sheet = .icon(row.id) })
  }

  private var addInside: some View {
    Button {
      context.model.activate(context.view)
      context.model.perform { $0.insert([BlockBranch(Block())], at: BlockPosition(parent: row.id, index: 0)) }
    } label: {
      Text("Nothing inside yet. Add a line.", tableName: "Blocks").shadowFont(.callout).foregroundStyle(ShadowColor.textTertiary)
        .frame(maxWidth: .infinity, minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac, alignment: .leading)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.leading, BlockMeasure.indent)
    .accessibilityIdentifier(BlocksAccessibilityID.part(.inside, row.id))
  }
}

/// What stands before the words of a line: a bullet, a number, a box, a chevron, or a callout's icon.
struct LineMarker: View {
  struct Actions {
    let check: (() -> Void)?
    let fold: (() -> Void)?
    let icon: (() -> Void)?
  }

  let row: BlockRow
  let block: Block
  let layout: PageLayout
  /// How deep a bulleted list is nested in others.
  let level: Int
  /// Nil where nothing can be done, as in a preview.
  let actions: Actions?
  @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

  var body: some View {
    switch block.type.known {
    case .bulleted: bullet.frame(width: BlockMeasure.indent, height: line).accessibilityHidden(true)
    case .numbered: number
    case .todo: box
    case .toggle, .heading1, .heading2, .heading3: if row.isFoldable { chevron }
    case .callout: icon
    case .quote: Color.clear.frame(width: BlockMeasure.barInset, height: 1)
    default: EmptyView()
    }
  }

  private var isTouch: Bool { ShadowDensity.current == .touch }
  private var size: CGFloat { BlockMeasure.bodySize(isSmall: layout.usesSmallText, isTouch: isTouch) * (isTouch ? scale : 1) }
  private var line: CGFloat { BlockMeasure.firstLine(of: block, isSmall: layout.usesSmallText, isTouch: isTouch) * (isTouch ? scale : 1) }
  private var ink: Color { block.attributes.color.map { FolioPalette.ink($0).color } ?? ShadowColor.textPrimary }

  @ViewBuilder
  private var bullet: some View {
    let side = size * 0.34
    switch level % 3 {
    case 0: Circle().fill(ink).frame(width: side, height: side)
    case 1: Circle().strokeBorder(ink, lineWidth: 1.2).frame(width: side, height: side)
    default: Rectangle().fill(ink).frame(width: side * 0.9, height: side * 0.9)
    }
  }

  private var number: some View {
    Text(verbatim: "\(row.number ?? "1").").font(.system(size: size)).monospacedDigit().foregroundStyle(ink)
      .fixedSize()
      .padding(.trailing, Spacing.space1)
      .frame(minWidth: BlockMeasure.indent, minHeight: line, alignment: .trailing)
      .accessibilityHidden(true)
  }

  @ViewBuilder
  private var box: some View {
    let state = block.isChecked ? Text("Checked", tableName: "Blocks") : Text("Not checked", tableName: "Blocks")
    let mark = Image(systemName: block.isChecked ? "checkmark.square.fill" : "square")
      .font(.system(size: size * 1.06))
      .foregroundStyle(block.isChecked ? AnyShapeStyle(ShadowColor.accent) : AnyShapeStyle(ShadowColor.borderControl))
      .frame(width: BlockMeasure.indent, height: line, alignment: .leading)
    if let check = actions?.check {
      Button(action: check) { mark.contentShape(Rectangle().inset(by: isTouch ? -10 : -2)) }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Done", tableName: "Blocks"))
        .accessibilityValue(state)
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier(BlocksAccessibilityID.part(.check, block.id))
    } else {
      mark.accessibilityLabel(state)
    }
  }

  @ViewBuilder
  private var chevron: some View {
    let mark = Image(systemName: row.isFolded ? "chevron.forward" : "chevron.down").font(.system(size: size * 0.72, weight: .semibold))
      .foregroundStyle(ShadowColor.textSecondary)
      .frame(width: BlockMeasure.indent, height: line)
    if let fold = actions?.fold {
      Button(action: fold) { mark.contentShape(Rectangle().inset(by: isTouch ? -10 : -2)) }
        .buttonStyle(.plain)
        .accessibilityLabel(row.isFolded ? Text("Unfold", tableName: "Blocks") : Text("Fold", tableName: "Blocks"))
        .accessibilityIdentifier(BlocksAccessibilityID.part(.fold, block.id))
    } else {
      mark.accessibilityHidden(true)
    }
  }

  private var icon: some View {
    Group {
      if let change = actions?.icon {
        Button(action: change) { iconMark.contentShape(Rectangle().inset(by: isTouch ? -8 : -2)) }
          .buttonStyle(.plain)
          .accessibilityLabel(Text("Icon", tableName: "Blocks"))
          .accessibilityValue(block.attributes.hasUnknownIcon ? Text(NewerVersion.name) : Text(verbatim: ""))
          .accessibilityIdentifier(BlocksAccessibilityID.part(.icon, block.id))
      } else {
        iconMark.accessibilityHidden(true)
      }
    }
    .padding(.leading, BlockMeasure.calloutPadding)
  }

  private var iconMark: some View {
    Group {
      if let icon = block.attributes.icon {
        PageIconView(icon: icon, variant: .page, side: size * 1.25)
      } else {
        Image(systemName: block.attributes.hasUnknownIcon ? NewerVersion.symbol : "lightbulb").font(.system(size: size)).foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .frame(width: BlockMeasure.calloutIcon, height: line, alignment: .leading)
  }
}

extension BlockSurroundings {
  nonisolated static func bulletLevel(of id: BlockID, in tree: BlockTree) -> Int {
    guard tree[id]?.type == .known(.bulleted) else { return 0 }
    return tree.ancestors(of: id).prefix { tree[$0]?.type.known?.isListItem ?? false }.count { tree[$0]?.type == .known(.bulleted) }
  }
}
