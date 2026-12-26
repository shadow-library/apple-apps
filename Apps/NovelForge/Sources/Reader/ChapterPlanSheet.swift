import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct ChapterPlanSheet: View {
  let chapter: Int
  let plan: ChapterPlanContent
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        field(Text("Title", tableName: "Reader"), plan.title)
        field(Text("What this chapter does", tableName: "Reader"), plan.chapterPurpose)
        field(Text("Direction", tableName: "Reader"), plan.direction)
        scenes
        field(Text("Ends on", tableName: "Reader"), plan.endingContract?.handoffState)
        if plan.scenes?.isEmpty ?? true { field(Text("Plan", tableName: "Reader"), plan.body) }
      }
      .frame(maxWidth: 720, alignment: .leading)
      .frame(maxWidth: .infinity)
      .padding(.vertical, Spacing.space4)
    }
    .shadowSheetHeader(
      Text("Chapter Plan", tableName: "Reader"), subtitle: Text("Chapter \(chapter)", tableName: "Reader"),
      cancel: ShadowSheetCancel(Text("Done", tableName: "Reader"), systemImage: "checkmark", identifier: ChapterAccessibilityID.planDone) { dismiss() }
    )
    .shadowSheetStyle(.partial)
  }

  @ViewBuilder
  private var scenes: some View {
    if let scenes = plan.scenes, !scenes.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space2) {
        Text("Scenes", tableName: "Reader").shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
        ForEach(Array(scenes.enumerated()), id: \.offset) { index, scene in
          HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
            Text(verbatim: "\(index + 1)").monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
            Text(verbatim: scene.scene.summary).foregroundStyle(ShadowColor.textPrimary).textSelection(.enabled)
          }
          .shadowFont(.body)
        }
      }
    }
  }

  @ViewBuilder
  private func field(_ label: Text, _ value: String?) -> some View {
    if let value = ChapterDisplay.title(value) {
      VStack(alignment: .leading, spacing: Spacing.space1) {
        label.shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
        Text(verbatim: value).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).textSelection(.enabled)
      }
    }
  }
}
