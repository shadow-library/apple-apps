import FolioCore
import ShadowDesignSystem
import SwiftUI

/// A template's first lines, small, as a picture on its card. It is drawn at a readable size and then made smaller, so that it keeps the page's proportions, and it
/// does not grow with the owner's text size: the card's own words do.
struct TemplateThumbnail: View {
  let sketch: TemplateSketch?
  private static let scale: CGFloat = 0.5

  var body: some View {
    GeometryReader { proxy in
      sheet
        .padding(Spacing.space5)
        .frame(width: proxy.size.width / Self.scale, height: proxy.size.height / Self.scale, alignment: .topLeading)
        .scaleEffect(Self.scale, anchor: .top)
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
    }
    .background(ShadowColor.surfaceApp)
    .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(ShadowColor.borderSubtle) }
    .dynamicTypeSize(.large)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  @ViewBuilder
  private var sheet: some View {
    if let sketch {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        if case .color(let color) = sketch.cover { FolioPalette.tint(color).frame(height: Spacing.space8).clipShape(RoundedRectangle(cornerRadius: Radius.md)) }
        if !sketch.title.isEmpty { Text(verbatim: sketch.title).shadowFont(.title3).foregroundStyle(ShadowColor.textPrimary).lineLimit(1) }
        if sketch.isDatabase {
          SketchTable(columns: sketch.columns, rows: sketch.rows)
        } else {
          ForEach(sketch.lines.indices, id: \.self) { index in SketchLine(line: sketch.lines[index]) }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct SketchLine: View {
  let line: TemplateSketch.Line
  private static let lineWidth: CGFloat = 240

  var body: some View {
    switch line {
    case .text(let mark, let words, let indent): text(mark, words).padding(.leading, CGFloat(indent) * Spacing.space5)
    case .divider: rule
    case .picture:
      RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
        .fill(ShadowColor.surfaceWell)
        .frame(height: Spacing.space10 * 1.5)
        .overlay { Image(systemName: "photo").foregroundStyle(ShadowColor.textTertiary) }
    case .table(let columns, let rows): grid(columns: min(columns, TemplateSketch.columnLimit), rows: min(max(rows, 1), 3))
    case .columns(let words):
      HStack(alignment: .top, spacing: Spacing.space3) {
        ForEach(words.indices, id: \.self) { index in
          VStack(alignment: .leading, spacing: Spacing.space2) {
            Text(verbatim: words[index]).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
            bar(0.9)
            bar(0.6)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
  }

  @ViewBuilder
  private func text(_ mark: TemplateSketch.Mark, _ words: String) -> some View {
    switch mark {
    case .heading(let level):
      Text(verbatim: words).shadowFont(level == 1 ? .title3 : .headline).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
    case .none:
      if words.isEmpty { bar(0.75) } else { plain(words) }
    case .quote:
      HStack(spacing: Spacing.space2) {
        RoundedRectangle(cornerRadius: Radius.sm).fill(ShadowColor.borderStrong).frame(width: Spacing.space05)
        plain(words)
      }
      .fixedSize(horizontal: false, vertical: true)
    case .callout(let color):
      plain(words)
        .padding(Spacing.space2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FolioPalette.tint(color), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    case .code: plain(words).monospaced()
    case .bullet: marked("circle.fill", words, isSmall: true)
    case .number(let number):
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
        Text(verbatim: "\(number).").shadowFont(.body).foregroundStyle(ShadowColor.textSecondary)
        content(words)
      }
    case .box(let isChecked): marked(isChecked ? "checkmark.square" : "square", words)
    case .toggle: marked("chevron.forward", words)
    case .link: marked("link", words)
    }
  }

  private func marked(_ symbol: String, _ words: String, isSmall: Bool = false) -> some View {
    HStack(spacing: Spacing.space2) {
      Image(systemName: symbol).imageScale(.small).scaleEffect(isSmall ? 0.4 : 1).foregroundStyle(ShadowColor.textSecondary)
      content(words)
    }
  }

  @ViewBuilder
  private func content(_ words: String) -> some View {
    if words.isEmpty { bar(0.6) } else { plain(words) }
  }

  private func plain(_ words: String) -> some View {
    Text(verbatim: words).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary).lineLimit(1)
  }

  /// An empty line, where the owner writes later.
  private func bar(_ share: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
      .fill(ShadowColor.surfaceWell)
      .frame(height: Spacing.space2)
      .padding(.trailing, (1 - share) * Self.lineWidth)
  }

  private var rule: some View { Rectangle().fill(ShadowColor.borderDefault).frame(height: 1).padding(.vertical, Spacing.space1) }

  private func grid(columns: Int, rows: Int) -> some View {
    VStack(spacing: Spacing.space1) {
      ForEach(0..<rows, id: \.self) { row in
        HStack(spacing: Spacing.space1) {
          ForEach(0..<columns, id: \.self) { _ in
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(row == 0 ? ShadowColor.fillTrack : ShadowColor.surfaceWell).frame(height: Spacing.space4)
          }
        }
      }
    }
  }
}

private struct SketchTable: View {
  let columns: [String]
  let rows: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: Spacing.space3) {
        Image(systemName: "textformat").frame(maxWidth: .infinity, alignment: .leading)
        ForEach(columns.indices, id: \.self) { index in Text(verbatim: columns[index]).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
      }
      .shadowFont(.subheadline)
      .foregroundStyle(ShadowColor.textSecondary)
      .padding(.vertical, Spacing.space2)
      ForEach(0..<max(rows.count, 4), id: \.self) { index in
        Rectangle().fill(ShadowColor.borderSubtle).frame(height: 1)
        HStack(spacing: Spacing.space3) {
          Text(verbatim: index < rows.count ? rows[index] : " ").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          ForEach(columns.indices, id: \.self) { _ in
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(ShadowColor.surfaceWell).frame(maxWidth: .infinity).frame(height: Spacing.space2)
          }
        }
        .shadowFont(.body)
        .foregroundStyle(ShadowColor.textPrimary)
        .padding(.vertical, Spacing.space2)
      }
    }
  }
}
