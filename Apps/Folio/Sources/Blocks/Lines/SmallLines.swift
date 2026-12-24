import FolioCore
import ShadowDesignSystem
import SwiftUI

struct DividerLine: View {
  let context: BlockContext
  let block: BlockModel

  var body: some View {
    DividerRule()
      .accessibilityElement()
      .accessibilityLabel(Text("Divider", tableName: "Blocks"))
      .accessibilityAction { context.choose(block.id) }
      .modifier(ObjectSelection(context: context, id: block.id, opens: false))
  }
}

struct DividerRule: View {
  var body: some View { Rectangle().fill(ShadowColor.borderDefault).frame(height: 1).frame(maxWidth: .infinity, minHeight: 12) }
}

/// An address with the title and the words the owner gave it. The app never asks the web for them.
struct BookmarkLine: View {
  let context: BlockContext
  let block: BlockModel

  private var attributes: BlockAttributes { block.block.attributes }

  var body: some View {
    Button {
      context.surface.openBookmark(block.block)
    } label: {
      BookmarkCard(attributes: attributes)
    }
    .buttonStyle(.plain)
    .contextMenu { BlockMenuContent(context: context, id: block.id) }
    .accessibilityHint(Text("Opens in the browser", tableName: "Blocks"))
    .accessibilityIdentifier(BlocksAccessibilityID.part(.open, block.id))
  }
}

struct BookmarkCard: View {
  let attributes: BlockAttributes

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.space3) {
      Image(systemName: "globe").foregroundStyle(ShadowColor.textSecondary).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        if let title = attributes.linkTitle, !title.isEmpty { Text(verbatim: title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(2) }
        if let summary = attributes.linkSummary, !summary.isEmpty { Text(verbatim: summary).shadowFont(.callout).foregroundStyle(ShadowColor.textSecondary).lineLimit(3) }
        if let url = attributes.url {
          Text(verbatim: url).shadowFont(.footnote).foregroundStyle(attributes.linkTitle?.isEmpty != false ? ShadowColor.accentText : ShadowColor.textSecondary).lineLimit(1)
            .truncationMode(
              .middle)
        } else {
          Text("Add an address", tableName: "Blocks").shadowFont(.callout).foregroundStyle(ShadowColor.textSecondary)
        }
      }
      Spacer(minLength: 0)
    }
    .modifier(BlockCard())
  }
}

/// The frame around a block that stands for something else: a page of the web, a file.
struct BlockCard: ViewModifier {
  func body(content: Content) -> some View {
    content
      .padding(Spacing.space3)
      .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget, alignment: .leading)
      .background(ShadowColor.surfaceCard, in: shape)
      .overlay { shape.strokeBorder(ShadowColor.borderSubtle) }
      .contentShape(shape)
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous) }
}

/// A page inside this one or elsewhere, under the title and icon it has now.
struct PageLinkLine: View {
  let context: BlockContext
  let block: BlockModel

  private var page: PageID? { block.block.attributes.page }

  var body: some View {
    let reference = page.flatMap { context.surface.references?[$0] }
    Button {
      if let page { context.surface.open(.page(page)) }
    } label: {
      PageLinkLabel(reference: reference, isKnown: context.surface.references != nil && !context.model.saveState.isBusy)
    }
    .buttonStyle(.plain)
    .disabled(page == nil || reference?.standing == .absent)
    .contextMenu { BlockMenuContent(context: context, id: block.id) }
    .accessibilityIdentifier(BlocksAccessibilityID.part(.open, block.id))
  }
}

extension PageEditorModel.SaveState {
  var isBusy: Bool { self != .saved }
}

struct PageLinkLabel: View {
  /// Nil until the page is read, or when it is gone.
  let reference: PageReference?
  let isKnown: Bool

  var body: some View {
    HStack(spacing: Spacing.space2) {
      if let page = reference?.page {
        PageIconView(icon: page.icon, variant: page.variant.known ?? .page)
        Text(verbatim: page.title.isEmpty ? String(localized: "Untitled", table: "Blocks") : page.title).fontWeight(.medium).foregroundStyle(ShadowColor.textPrimary)
          .underline(color: ShadowColor.borderStrong)
          .lineLimit(2)
        if reference?.standing.isTrashed == true { Text("In the trash", tableName: "Blocks").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      } else if isGone {
        Image(systemName: "questionmark.square.dashed").foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
        Text("This page is gone", tableName: "Blocks").foregroundStyle(ShadowColor.textSecondary)
      } else {
        PageIconView(icon: nil, variant: .page)
        Text("Link to Page", tableName: "Blocks").foregroundStyle(ShadowColor.textTertiary)
      }
      Spacer(minLength: 0)
    }
    .shadowFont(.body)
    .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : 32)
    .contentShape(Rectangle())
  }

  private var isGone: Bool { reference?.standing == .absent || (reference == nil && isKnown) }
}

/// The page's headings, each a way to its place.
struct ContentsLine: View {
  let context: BlockContext
  let block: BlockModel
  @State private var outline: PageOutline?

  var body: some View {
    Group {
      if let outline, outline.entries.isEmpty {
        Text("Headings on this page appear here.", tableName: "Blocks").shadowFont(.callout).foregroundStyle(ShadowColor.textSecondary)
          .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
      } else {
        VStack(alignment: .leading, spacing: 0) { ForEach(outline?.entries ?? []) { entry($0) } }
      }
    }
    .modifier(ObjectSelection(context: context, id: block.id, opens: false))
    .task(id: context.model.revision) {
      if outline != nil {
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
      }
      let new = PageOutline(of: context.tree)
      if new != outline { outline = new }
    }
  }

  private func entry(_ entry: PageOutline.Entry) -> some View {
    Button {
      context.surface.window?.navigator.push(.page(context.model.page), focus: entry.id)
    } label: {
      OutlineLabel(entry: entry)
    }
    .buttonStyle(.plain)
    .accessibilityHint(Text("Goes to the heading", tableName: "Blocks"))
    .accessibilityIdentifier(BlocksAccessibilityID.heading(block.id, entry.id))
  }
}

struct OutlineLabel: View {
  let entry: PageOutline.Entry

  var body: some View {
    Text(verbatim: entry.title).shadowFont(.callout).foregroundStyle(ShadowColor.textSecondary).lineLimit(2).multilineTextAlignment(.leading)
      .padding(.leading, CGFloat(entry.depth) * Spacing.space5)
      .frame(maxWidth: .infinity, minHeight: IconButton.side, alignment: .leading)
      .contentShape(Rectangle())
  }
}

/// A block of a kind this version does not know. It stays as it is and can be moved, and its words, where it has any, can be read.
struct UnknownLine: View {
  let context: BlockContext
  let block: BlockModel

  var body: some View { UnknownCard(block: block.block, layout: context.layout).modifier(ObjectSelection(context: context, id: block.id, opens: false)) }
}

struct UnknownCard: View {
  let block: Block
  let layout: PageLayout

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Label {
        Text("A newer version of Shadow Folio made this block. It stays as it is.", tableName: "Blocks")
      } icon: {
        Image(systemName: "puzzlepiece")
      }
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
      if !block.text.isEmpty { BlockTextLabel(text: block.text, style: BlockTextStyle(font: layout.font, isSmall: layout.usesSmallText)) }
    }
    .modifier(BlockCard())
  }
}
