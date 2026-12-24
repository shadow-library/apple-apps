import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// How long the page is, and when it was made and edited.
struct PageInfo: View {
  let model: PageModel
  let contents: PageContents
  @State private var counts: PageStatistics?

  private var page: PageRecord { contents.header.page }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        Text("Page Info", tableName: "Page").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.space5, verticalSpacing: Spacing.space2) {
          if let editor = model.editor, page.variant == .page {
            fact(Text("Words", tableName: "Page"), counts.map { Text(verbatim: $0.words.formatted()) }, PageAccessibilityID.infoWords)
            fact(Text("Characters", tableName: "Page"), counts.map { Text(verbatim: $0.characters.formatted()) }, PageAccessibilityID.infoCharacters)
            fact(Text("Without spaces", tableName: "Page"), counts.map { Text(verbatim: $0.charactersWithoutSpaces.formatted()) }, PageAccessibilityID.infoDense)
            fact(Text("Reading time", tableName: "Page"), counts.map { readingTime($0.readingMinutes) }, PageAccessibilityID.infoReading)
              .task(id: editor.revision) { await count(editor) }
          }
          fact(Text("Created", tableName: "Page"), date(page.createdAt), PageAccessibilityID.infoCreated)
          fact(Text("Edited", tableName: "Page"), date(page.editedAt), PageAccessibilityID.infoEdited)
        }
      }
      .padding(Spacing.space4)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(minWidth: 240, idealWidth: 280)
    .presentationCompactAdaptation(.popover)
    .accessibilityIdentifier(PageAccessibilityID.info)
  }

  private func fact(_ name: Text, _ value: Text?, _ identifier: String) -> some View {
    GridRow {
      name.foregroundStyle(ShadowColor.textSecondary)
      // The place of a number that is still being counted is kept.
      (value ?? Text(verbatim: "–")).foregroundStyle(ShadowColor.textPrimary).monospacedDigit().textSelection(.enabled).accessibilityIdentifier(identifier)
    }
    .shadowFont(.callout)
  }

  private func readingTime(_ minutes: Int) -> Text {
    minutes == 0 ? Text(verbatim: "–") : Text(Duration.seconds(minutes * 60), format: .units(allowed: [.hours, .minutes], width: .abbreviated))
  }

  private func date(_ millis: Int64) -> Text {
    Text(Date(timeIntervalSince1970: TimeInterval(millis) / 1000), format: Date.FormatStyle(date: .abbreviated, time: .shortened))
  }

  private func count(_ editor: PageEditorModel) async {
    if counts != nil { try? await Task.sleep(for: .milliseconds(300)) }
    guard !Task.isCancelled else { return }
    counts = await Self.statistics(of: editor.editor.tree)
  }

  @concurrent
  private nonisolated static func statistics(of tree: BlockTree) async -> PageStatistics { PageStatistics(of: tree) }
}
