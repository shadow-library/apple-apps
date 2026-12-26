import NovelForgeCore
import ShadowDesignSystem
import ShadowReading
import SwiftUI

struct ProseImages {
  static let none = ProseImages(urls: [:], removed: [])

  let urls: [String: URL]
  let removed: Set<String>
}

struct ProseView: View {
  private let blocks: [Block]
  private let images: ProseImages

  /// `images` are the files of the novel's images by key, for text that places them.
  init(markdown: String, keepsLineBreaks: Bool = true, images: ProseImages = .none) {
    blocks = ProseBlocks.parse(markdown, keepsLineBreaks: keepsLineBreaks)
    self.images = images
  }

  var body: some View {
    ProseBlockList(blocks: blocks, images: images)
      .frame(maxWidth: .infinity, alignment: .leading)
      .textSelection(.enabled)
  }
}

private struct ProseBlockList: View {
  let blocks: [Block]
  let images: ProseImages
  var spacing = Spacing.space4
  var isAside = false

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in view(for: block) }
    }
  }

  private var color: Color { isAside ? ShadowColor.textSecondary : ShadowColor.textPrimary }

  @ViewBuilder
  private func view(for block: Block) -> some View {
    switch block {
    case .heading(let level, let runs):
      Text(ProseBlocks.attributed(runs)).shadowFont(level == 1 ? .title2 : level == 2 ? .title3 : .headline).foregroundStyle(ShadowColor.textPrimary)
        .proseDirection(of: runs.plainText)
        .accessibilityAddTraits(.isHeader)
    case .paragraph(let runs):
      Text(ProseBlocks.attributed(runs)).shadowFont(.body).foregroundStyle(color).lineSpacing(Spacing.space1).proseDirection(of: runs.plainText)
    case .blockquote(let blocks):
      AnyView(ProseBlockList(blocks: blocks, images: images, spacing: Spacing.space2, isAside: true))
        .padding(.leading, Spacing.space4)
        .overlay(alignment: .leading) { Rectangle().fill(ShadowColor.borderDefault).frame(width: 2) }
    case .list(let list):
      ProseList(list: list, level: 0, color: color).proseDirection(of: list.items.first?.runs.plainText ?? "")
    case .thematicBreak:
      Text(verbatim: "* * *").shadowFont(.body).foregroundStyle(ShadowColor.textTertiary).frame(maxWidth: .infinity)
        .accessibilityLabel(Text(ChapterFormat.sceneBreak.label))
    case .image(let image):
      let key = Self.key(of: image)
      ProseImage(caption: image.alt, url: key.flatMap { images.urls[$0] }, isRemoved: key.map(images.removed.contains) ?? false)
    case .codeBlock(_, let text):
      Text(verbatim: text).shadowFont(.monoBody).foregroundStyle(color).padding(Spacing.space3).frame(maxWidth: .infinity, alignment: .leading)
        .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg))
    case .table(let table):
      ProseTable(table: table).padding(.vertical, Spacing.space1)
    case .panel(let panel):
      ProsePanel(panel: panel) { AnyView(ProseBlockList(blocks: panel.blocks, images: images, spacing: Spacing.space2, isAside: panel.kind == .note)) }
    case .footnote(let footnote):
      Text(AttributedString("\(footnote.number). ") + ProseBlocks.attributed(footnote.runs)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        .proseDirection(of: footnote.runs.plainText)
    }
  }

  private static func key(of image: ImageBlock) -> String? {
    switch image.source {
    case .local(let target), .missing(let target): ImageMarkup.image(fromTarget: target)
    case .remote: nil
    }
  }
}

private struct ProseList: View {
  let list: ListBlock
  let level: Int
  let color: Color

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ForEach(Array(list.items.enumerated()), id: \.offset) { index, item in
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
          Text(verbatim: list.isOrdered ? "\(list.start + index)." : level == 0 ? "•" : "◦").monospacedDigit()
          Text(ProseBlocks.attributed(item.runs))
        }
        .shadowFont(.body)
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
        ForEach(Array(item.lists.enumerated()), id: \.offset) { _, nested in
          AnyView(ProseList(list: nested, level: level + 1, color: color)).padding(.leading, Spacing.space5)
        }
      }
    }
  }
}

private struct ProseTable: View {
  /// Past this many columns the cells of a phone's page would break in the middle of words, so the table scrolls sideways instead.
  private static let fittingColumns = 4

  let table: TableBlock

  var body: some View {
    if table.columnCount > Self.fittingColumns {
      ScrollView(.horizontal) { grid }.scrollIndicators(.automatic)
    } else {
      grid
    }
  }

  private var grid: some View {
    Grid(alignment: .topLeading, horizontalSpacing: Spacing.space4, verticalSpacing: Spacing.space2) {
      if table.hasHeader {
        GridRow { cells(table.header, isHeader: true) }
        Rectangle().fill(ShadowColor.borderDefault).frame(height: 1).gridCellUnsizedAxes(.horizontal).accessibilityHidden(true)
      }
      ForEach(Array(table.rows.enumerated()), id: \.offset) { index, row in
        if index > 0 { Rectangle().fill(ShadowColor.borderSubtle).frame(height: 1).gridCellUnsizedAxes(.horizontal).accessibilityHidden(true) }
        GridRow { cells(row, isHeader: false) }
      }
    }
  }

  private func cells(_ row: [[InlineRun]], isHeader: Bool) -> some View {
    ForEach(Array(table.alignments.enumerated()), id: \.offset) { column, alignment in
      let runs = column < row.count ? row[column] : []
      Text(ProseBlocks.attributed(runs))
        .shadowFont(isHeader ? .footnote : .subheadline)
        .fontWeight(isHeader ? .semibold : nil)
        .foregroundStyle(isHeader ? ShadowColor.textSecondary : ShadowColor.textPrimary)
        .multilineTextAlignment(alignment.text)
        .gridColumnAlignment(alignment.column)
        .accessibilityLabel(Text(verbatim: spoken(runs.plainText, column: column, isHeader: isHeader)))
        .accessibilityHidden(runs.plainText.isEmpty)
    }
  }

  private func spoken(_ text: String, column: Int, isHeader: Bool) -> String {
    guard !isHeader, column > 0, column < table.header.count else { return text }
    let header = table.header[column].plainText
    return header.isEmpty ? text : "\(header): \(text)"
  }
}

extension TableBlock.Alignment {
  fileprivate var text: TextAlignment {
    switch self {
    case .natural, .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }

  fileprivate var column: HorizontalAlignment {
    switch self {
    case .natural, .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}

private struct ProsePanel<Content: View>: View {
  let panel: PanelBlock
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      if let title = panel.title {
        Text(verbatim: title).shadowFont(.headline).foregroundStyle(panel.kind == .system ? ShadowColor.accentText : ShadowColor.textPrimary)
          .frame(maxWidth: .infinity, alignment: panel.kind == .system ? .center : .leading)
          .accessibilityAddTraits(.isHeader)
      }
      content
    }
    .padding(Spacing.space4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(panel.kind == .note ? Color.clear : ShadowColor.surfaceWell, in: shape)
    .overlay { if panel.kind == .system { shape.strokeBorder(ShadowColor.accentText, lineWidth: 1) } }
    .overlay(alignment: .leading) {
      if panel.kind == .letter || panel.kind == .note { Rectangle().fill(ShadowColor.borderStrong).frame(width: 3) }
    }
    .clipShape(shape)
    .accessibilityElement(children: .contain)
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.lg) }
}

struct ProseImage: View {
  private static let maximumPixels = 1600

  let caption: String
  let url: URL?
  var isRemoved = false
  @State private var picture: CGImage?
  @State private var isUnreadable = false

  var body: some View {
    VStack(spacing: Spacing.space2) {
      if let picture {
        Image(decorative: picture, scale: 1).resizable().scaledToFit().frame(maxHeight: 420).clipShape(RoundedRectangle(cornerRadius: Radius.lg))
      } else if url == nil || isUnreadable {
        Label(title: { absence }, icon: { Image(systemName: "photo") })
          .shadowFont(.footnote).foregroundStyle(ShadowColor.textTertiary)
      } else {
        ProgressView()
      }
      if !caption.isEmpty {
        Text(verbatim: caption).shadowFont(.footnote).italic().foregroundStyle(ShadowColor.textSecondary).multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isImage)
    .accessibilityLabel(caption.isEmpty ? Text("Image", tableName: "Images") : Text(verbatim: caption))
    .accessibilityValue(url == nil || isUnreadable ? absence : Text(verbatim: ""))
    .task(id: url) {
      guard let url else {
        picture = nil
        return
      }
      picture = await ImageEncoder.thumbnail(of: url, maximumPixels: Self.maximumPixels)
      isUnreadable = picture == nil
    }
  }

  private var absence: Text {
    isRemoved ? Text("This image was removed", tableName: "Images") : Text("This image isn’t on this device", tableName: "Images")
  }
}
