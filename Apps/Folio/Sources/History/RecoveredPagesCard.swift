import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Pages this device brought back after another one had deleted them for good. They wait among the conflicts until each was opened or dismissed here.
struct RecoveredPagesCard: View {
  let pages: [RecoveredPage]
  let today: CivilDate
  let open: (RecoveredPage) -> Void
  let dismiss: (RecoveredPage) -> Void

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        Text(
          "Another device deleted these pages for good before your latest changes reached it. What this device still had of them is on new pages.", tableName: "History"
        )
        .shadowFont(.subheadline)
        .foregroundStyle(ShadowColor.textSecondary)
        ForEach(pages) { page in
          ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.space3) {
              words(page)
              Spacer(minLength: Spacing.space3)
              buttons(page)
            }
            VStack(alignment: .leading, spacing: Spacing.space2) {
              words(page)
              HStack(spacing: Spacing.space2) { buttons(page) }
            }
          }
        }
      }
    } header: {
      Text("Brought back", tableName: "History").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(HistoryAccessibilityID.recovered)
  }

  private func words(_ recovered: RecoveredPage) -> some View {
    HStack(spacing: Spacing.space3) {
      PageIconView(icon: recovered.page.icon, variant: recovered.page.variant.known ?? .page, side: Spacing.space5).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text(verbatim: HistoryWords.title(recovered.page.title)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(2)
        Text(verbatim: HistoryWords.moment(Date(timeIntervalSince1970: Double(recovered.recoveredAt) / 1000), today: today))
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(HistoryAccessibilityID.recovered(recovered.id))
  }

  @ViewBuilder
  private func buttons(_ recovered: RecoveredPage) -> some View {
    Button {
      open(recovered)
    } label: {
      Text("Open Page", tableName: "History")
    }
    .buttonStyle(.shadowBordered)
    .accessibilityIdentifier(HistoryAccessibilityID.recoveredOpen(recovered.id))
    Button {
      dismiss(recovered)
    } label: {
      Text("Dismiss", tableName: "History")
    }
    .buttonStyle(.shadowPlain)
    .accessibilityIdentifier(HistoryAccessibilityID.recoveredDismiss(recovered.id))
  }
}
