import FolioCore
import ShadowDesignSystem
import SwiftUI

/// Which blocks of a preview are new, gone or changed.
nonisolated enum BlockChange: Hashable {
  case added, removed, changed

  var color: FolioColor {
    switch self {
    case .added: .green
    case .removed: .red
    case .changed: .yellow
    }
  }
}

/// A page's blocks where nothing can be edited: versions, templates and conflicts.
struct BlocksPreview: View {
  let tree: BlockTree
  var changes: [BlockID: BlockChange] = [:]

  var body: some View { PreviewLines(tree: tree, column: nil, look: PreviewLook(changes: changes)) }
}

/// What the lines of a preview share.
struct PreviewLook: Equatable {
  var layout = PageLayout()
  var changes: [BlockID: BlockChange] = [:]
  /// Known where a page shows reusable blocks; elsewhere they are named.
  var synced: SyncedContent?
  var path: [TemplateID] = []
}

/// The lines of a tree or of one column in it. Nothing is folded: what is in a preview can be read.
struct PreviewLines: View {
  let tree: BlockTree
  let column: BlockID?
  let look: PreviewLook
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    let rows = column.map { tree.rows(in: $0) } ?? tree.rows()
    Group {
      // What is inside a line of another list has to know its height at once.
      if column == nil, look.path.isEmpty { LazyVStack(alignment: .leading, spacing: 0) { lines(rows) } } else { VStack(alignment: .leading, spacing: 0) { lines(rows) } }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func lines(_ rows: [BlockRow]) -> some View {
    ForEach(rows) { row in
      PreviewLine(tree: tree, row: row, around: BlockSurroundings(of: row, in: tree, isFirst: row.id == rows.first?.id, isCompact: sizeClass == .compact), look: look)
    }
  }
}

private struct PreviewLine: View {
  let tree: BlockTree
  let row: BlockRow
  let around: BlockSurroundings
  let look: PreviewLook

  var body: some View {
    if let block = tree[row.id] {
      PreviewContent(tree: tree, block: block, row: row, look: look)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: around.top, leading: around.leading, bottom: around.bottom, trailing: around.trailing))
        .background { LineBands(bands: around.bands) }
        .modifier(ChangeMark(change: look.changes[row.id], hasRoom: !look.changes.isEmpty))
    }
  }
}

/// Says beside a line what happened to it, by a sign as well as by color.
private struct ChangeMark: ViewModifier {
  let change: BlockChange?
  let hasRoom: Bool

  func body(content: Content) -> some View {
    if hasRoom {
      HStack(alignment: .top, spacing: 0) {
        Image(systemName: symbol ?? "plus").font(.caption.weight(.bold)).foregroundStyle(ShadowColor.textPrimary)
          .frame(width: Spacing.space6)
          .padding(.top, Spacing.space2)
          .opacity(change == nil ? 0 : 1)
          .accessibilityHidden(change == nil)
          .accessibilityLabel(words)
        content.opacity(change == .removed ? 0.6 : 1)
      }
      .background { if let change { RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(FolioPalette.tint(change.color)).padding(.vertical, 1) } }
      .accessibilityElement(children: .combine)
    } else {
      content
    }
  }

  private var symbol: String? {
    switch change {
    case .added: "plus"
    case .removed: "minus"
    case .changed: "pencil"
    case nil: nil
    }
  }

  private var words: Text {
    switch change {
    case .added: Text("Added", tableName: "Blocks")
    case .removed: Text("Removed", tableName: "Blocks")
    case .changed: Text("Changed", tableName: "Blocks")
    case nil: Text(verbatim: "")
    }
  }
}

private struct PreviewContent: View {
  let tree: BlockTree
  let block: Block
  let row: BlockRow
  let look: PreviewLook

  var body: some View {
    switch block.type.known {
    case .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout:
      HStack(alignment: .top, spacing: 0) {
        LineMarker(row: row, block: block, layout: look.layout, level: BlockSurroundings.bulletLevel(of: row.id, in: tree), actions: nil)
        words(block.text, style(BlockContext.role(of: block))).accessibilityAddTraits(block.type.known?.isHeading == true ? .isHeader : [])
      }
    case .code: CodeWell(code: block.text.plain, style: style(.code), wraps: block.attributes.wrapsLines) { BlockTextLabel(text: block.text, style: style(.code)) }
    case .divider: DividerRule()
    case .image: picture
    case .file: if let file = block.attributes.file { FileLabel(file: file).modifier(BlockCard()) } else { named }
    case .bookmark: BookmarkCard(attributes: block.attributes)
    case .table: PreviewTable(tree: tree, block: block, look: look)
    case .columns:
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: Spacing.space5) { columns(narrowest: BlockMeasure.narrowestColumn) }
        VStack(alignment: .leading, spacing: Spacing.space4) { columns(narrowest: 0) }
      }
    case .contents: PreviewContents(tree: tree)
    case .synced:
      if let synced = look.synced, let template = block.attributes.template {
        SyncedBody(state: synced.state(of: template, inside: look.path), content: synced, path: look.path + [template], layout: look.layout, isKnown: true)
      } else {
        named
      }
    case .conditional: ConditionLabel(condition: block.attributes.conditionDraft, fields: []).padding(.leading, BlockMeasure.barInset)
    case .pageLink, .databaseView: if let page = block.attributes.page { PreviewLink(page: page) } else { named }
    case .tableRow, .column: named
    case nil: UnknownCard(block: block, layout: look.layout)
    }
  }

  private func style(_ role: BlockTextStyle.Role) -> BlockTextStyle {
    BlockTextStyle(
      role: role, font: look.layout.font, isSmall: look.layout.usesSmallText, color: block.type == .callout ? nil : block.attributes.color,
      isDone: block.type == .todo && block.isChecked)
  }

  private func words(_ text: RichText, _ style: BlockTextStyle) -> some View { BlockTextLabel(text: text, style: style).frame(maxWidth: .infinity, alignment: .leading) }

  @ViewBuilder
  private var picture: some View {
    if let file = block.attributes.file {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        PreviewPicture(file: file, permille: block.attributes.widthPermille)
          .accessibilityElement()
          .accessibilityLabel(Text(verbatim: block.attributes.caption.isEmpty ? BlockNames.title(of: .image) : block.attributes.caption.plain))
        if !block.attributes.caption.isEmpty { words(block.attributes.caption, style(.caption)) }
      }
    } else {
      named
    }
  }

  private func columns(narrowest: CGFloat) -> some View {
    ForEach(tree.columns(of: block.id), id: \.self) { PreviewLines(tree: tree, column: $0, look: look).frame(minWidth: narrowest, maxWidth: .infinity, alignment: .topLeading) }
  }

  /// A block that shows something from elsewhere, named by its kind.
  private var named: some View {
    Label(BlockNames.title(of: block), systemImage: block.type.known.map { BlockNames.systemImage(of: $0) } ?? NewerVersion.symbol)
      .shadowFont(.callout)
      .foregroundStyle(ShadowColor.textSecondary)
      .modifier(BlockCard())
  }
}

/// The page a block points to, under its title of today.
private struct PreviewLink: View {
  let page: PageID
  @State private var references: PageReferences?
  @Environment(FolioServices.self) private var services

  var body: some View {
    PageLinkLabel(reference: references?[page], isKnown: references != nil)
      .accessibilityElement(children: .combine)
      .task(id: page) {
        do {
          for try await found in services.workspace.observe(PageReferences.kinds, { [page] in try PageReferences.load([page], in: $0) }) { references = found }
        } catch {}
      }
  }
}

private struct PreviewPicture: View {
  let file: FileReference
  let permille: Int?
  @State private var available: CGFloat = 0

  var body: some View {
    let size = ImageMeasure.size(of: file, permille: permille, in: available)
    AttachmentImage(file: file, side: max(size.width, size.height))
      .frame(width: size.width, height: size.height)
      .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
      .frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { available = $0 }
  }
}

private struct PreviewContents: View {
  let tree: BlockTree

  var body: some View { VStack(alignment: .leading, spacing: 0) { ForEach(PageOutline(of: tree).entries) { OutlineLabel(entry: $0) } } }
}

private struct PreviewTable: View {
  let tree: BlockTree
  let block: Block
  let look: PreviewLook
  @State private var available: CGFloat = 0

  var body: some View {
    if let grid = tree.table(block.id) {
      let widths = TableWidths.widths(of: grid.columns, in: available)
      ScrollView(.horizontal) {
        LongRows(count: grid.rows.count) { indices in
          ForEach(indices.map { (index: $0, id: grid.rows[$0]) }, id: \.id) { row($0.id, $0.index, grid, widths) }
        }
        .overlay(alignment: .topLeading) { TableLines(widths: widths) }
      }
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { available = $0 }
    }
  }

  private func row(_ id: BlockID, _ index: Int, _ grid: TableGrid, _ widths: [CGFloat]) -> some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Array(zip(grid.columns, widths).enumerated()), id: \.element.0.id) { number, item in
        cell(tree[id]?.attributes.cells[item.0.id] ?? .empty, isHeader: isHeader(index, number)).frame(width: item.1, alignment: .leading)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .background { if let change = look.changes[id] { FolioPalette.tint(change.color) } }
    .overlay(alignment: .bottom) { if index < grid.rows.count - 1 { ShadowColor.borderSubtle.frame(height: 1) } }
  }

  private func isHeader(_ row: Int, _ column: Int) -> Bool { (row == 0 && block.attributes.hasHeaderRow) || (column == 0 && block.attributes.hasHeaderColumn) }

  private func cell(_ text: RichText, isHeader: Bool) -> some View {
    BlockTextLabel(text: text, style: BlockTextStyle(role: isHeader ? .headerCell : .cell, font: look.layout.font, isSmall: look.layout.usesSmallText))
      .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
      .padding(.horizontal, Spacing.space2)
      .padding(.vertical, 6)
      .frame(maxHeight: .infinity, alignment: .topLeading)
      .background { if isHeader { ShadowColor.surfaceWell } }
  }
}
