import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct ChapterRowView: View {
  let row: ChapterRow
  let heading: String?
  let isCursor: Bool
  let hasUnsavedWork: Bool

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: Spacing.space1) {
          number
          details
          HStack(spacing: Spacing.space2) { status }
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
          number
          details
          Spacer(minLength: Spacing.space2)
          status
        }
      }
    }
    .alignmentGuide(.listRowSeparatorLeading) { $0[explicit: .chapterTitle] ?? $0[.leading] }
    .accessibilityElement(children: .combine)
  }

  private var number: some View {
    Text(verbatim: ChapterDisplay.number(row.chapter)).shadowFont(.monoBody).foregroundStyle(ShadowColor.textSecondary)
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      titleText.shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
      if isCursor { Text("The story continues here", tableName: "Reader").shadowFont(.caption).foregroundStyle(ShadowColor.accentText) }
      if row.hasUnreadableCanon { Text("Its final text cannot be read by this version", tableName: "Reader").shadowFont(.caption).foregroundStyle(ShadowColor.warningText) }
    }
    .alignmentGuide(.chapterTitle) { $0[.leading] }
  }

  @ViewBuilder
  private var status: some View {
    let stage = ChapterDisplay.stage(of: row)
    if hasUnsavedWork {
      Image(systemName: "pencil.circle.fill").foregroundStyle(ShadowColor.warningText).help(Text("Has changes that are not saved yet", tableName: "Reader"))
        .accessibilityLabel(Text("Has changes that are not saved yet", tableName: "Reader"))
    }
    Label(title: { stage.label }, icon: { Image(systemName: stage.systemImage) }).shadowFont(.caption).foregroundStyle(stage.color)
  }

  private var titleText: Text {
    guard let title = ChapterDisplay.title(heading) else { return Text("Chapter \(row.chapter)", tableName: "Reader") }
    return Text(verbatim: title)
  }
}

private nonisolated enum ChapterTitleAlignment: AlignmentID {
  static func defaultValue(in context: ViewDimensions) -> CGFloat { context[HorizontalAlignment.leading] }
}

extension HorizontalAlignment {
  fileprivate nonisolated static let chapterTitle = HorizontalAlignment(ChapterTitleAlignment.self)
}
