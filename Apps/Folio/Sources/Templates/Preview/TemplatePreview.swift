import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The page a template would make with these answers. It follows every change without leaving the main thread waiting, and shows the last result until the next is
/// ready.
struct TemplatePreview: View {
  let content: TemplateContent
  let answers: FormAnswers
  let context: TemplateContext
  /// Told what the page would be called, for a title field that shows it while it is empty.
  var onTitle: (String) -> Void = { _ in }
  @State private var rendered: RenderedTemplate?

  private struct Input: Equatable {
    let content: TemplateContent
    let answers: FormAnswers
    let context: TemplateContext
  }

  var body: some View {
    Group {
      if let rendered {
        TemplatePreviewPage(page: rendered)
      } else {
        ShadowLoading(Text("Making the preview", tableName: "Templates"), extent: .section)
      }
    }
    .task(id: Input(content: content, answers: answers, context: context)) {
      if rendered != nil {
        do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
      }
      let next = await RenderedTemplate.make(content, answers: answers, in: context)
      guard !Task.isCancelled, let next else { return }
      if next != rendered { rendered = next }
      onTitle(next.title)
    }
  }
}

private struct TemplatePreviewPage: View {
  let page: RenderedTemplate

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if case .color(let color) = page.cover { FolioPalette.tint(color).frame(height: Spacing.space10 * 2).accessibilityHidden(true) }
      VStack(alignment: .leading, spacing: Spacing.space4) {
        VStack(alignment: .leading, spacing: Spacing.space2) {
          if page.icon != nil { PageIconView(icon: page.icon, variant: page.table == nil ? .page : .database, side: Spacing.space8) }
          Text(verbatim: TemplateWords.pageTitle(page.title))
            .shadowFont(.title2)
            .foregroundStyle(page.title.isEmpty ? ShadowColor.textTertiary : ShadowColor.textPrimary)
            .accessibilityAddTraits(.isHeader)
          if !page.summary.isEmpty { Text(verbatim: page.summary).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary) }
        }
        if let table = page.table {
          DatabaseSampleView(sample: table)
        } else if page.blocks.isEmpty {
          Text("The page starts empty.", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        } else {
          BlocksPreview(tree: page.blocks)
        }
        if !page.pages.isEmpty { subpages }
      }
      .padding(Spacing.space5)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ShadowColor.surfaceApp)
    .clipShape(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
    .overlay { RoundedRectangle(cornerRadius: Radius.xl, style: .continuous).strokeBorder(ShadowColor.borderSubtle) }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(TemplatesAccessibilityID.preview)
  }

  private var subpages: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text("Pages inside it", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      ForEach(page.pages) { page in
        HStack(spacing: Spacing.space2) {
          PageIconView(icon: page.icon, variant: page.variant.known ?? .page)
          Text(verbatim: TemplateWords.pageTitle(page.title)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
      }
    }
  }
}

/// A database's columns and first rows. It scrolls sideways, since a narrow sheet has no room for more than two columns.
private struct DatabaseSampleView: View {
  let sample: DatabaseSample
  @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 132

  private var names: [String] { [String(localized: "Name", table: "Templates")] + sample.columns }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ScrollView(.horizontal) {
        Grid(alignment: .leading, horizontalSpacing: Spacing.space4, verticalSpacing: Spacing.space2) {
          GridRow {
            ForEach(names.indices, id: \.self) { index in
              Text(verbatim: names[index]).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).frame(width: columnWidth, alignment: .leading)
            }
          }
          ForEach(sample.rows.indices, id: \.self) { index in
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow {
              ForEach(sample.rows[index].indices, id: \.self) { column in
                Text(verbatim: sample.rows[index][column]).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).frame(width: columnWidth, alignment: .leading)
              }
            }
          }
        }
        .padding(.vertical, Spacing.space1)
      }
      .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
      if sample.rows.isEmpty { Text("It starts without rows.", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary) }
      if sample.hiddenColumns > 0 {
        Text("and \(sample.hiddenColumns) more columns", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
    }
  }
}
