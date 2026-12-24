import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Two texts of one place, the words only one of them has marked, and the choice between them.
struct ConflictCard: View {
  private static let sideWidth: CGFloat = 230

  let item: ConflictItem
  let today: CivilDate
  let isBusy: Bool
  let show: () -> Void
  let settle: (ConflictChoice) -> Void

  private var isRemoved: Bool { item.current == nil }
  private var subject: ConflictSubject { ConflictSubject(item) }

  var body: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        Text(subject.explanation(isRemoved: isRemoved)).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: Spacing.space3) { sides.frame(minWidth: Self.sideWidth, idealWidth: Self.sideWidth, maxWidth: .infinity, alignment: .topLeading) }
            .fixedSize(horizontal: false, vertical: true)
          VStack(alignment: .leading, spacing: Spacing.space3) { sides }
        }
        if !item.diff.addsOrRemoves, item.diff.isRestyled {
          Text("The words are the same. Only their style differs.", tableName: "History").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
      }
    } header: {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: subject.title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
          Text("Noticed: \(HistoryWords.moment(keptAt, today: today))", tableName: "History").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        Spacer(minLength: Spacing.space2)
        Button(action: show) { Text("Show on Page", tableName: "History") }
          .buttonStyle(.shadowPlain)
          .accessibilityIdentifier(HistoryAccessibilityID.showOnPage(item.id))
      }
    } footer: {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: Spacing.space2) { choices }
        VStack(alignment: .leading, spacing: Spacing.space2) { choices }
      }
      .disabled(isBusy)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(HistoryAccessibilityID.conflict(item.id))
  }

  private var keptAt: Date { Date(timeIntervalSince1970: Double(item.keptAt) / 1000) }

  @ViewBuilder
  private var sides: some View {
    if isRemoved {
      side(Text("The text that was kept", tableName: "History"), [DiffPiece(change: .same, text: item.kept)])
    } else {
      side(Text("On the page now", tableName: "History"), DiffText.side(item.diff, .added))
      side(Text("The other text", tableName: "History"), DiffText.side(item.diff, .removed))
    }
  }

  private func side(_ title: Text, _ pieces: [DiffPiece]) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      title.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      if pieces.allSatisfy({ $0.text.isEmpty }) {
        Text("Empty", tableName: "History").shadowFont(.body).foregroundStyle(ShadowColor.textTertiary)
      } else {
        Text(DiffText.attributed(pieces, .side)).shadowFont(item.type == .known(.code) ? .monoBody : .body).foregroundStyle(ShadowColor.textPrimary).textSelection(.enabled)
      }
    }
    .padding(Spacing.space3)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue(Text(verbatim: DiffText.spokenSide(pieces)))
  }

  private var choices: some View {
    ForEach(ConflictChoice.choices(isRemoved: isRemoved), id: \.self) { choice in
      Button {
        settle(choice)
      } label: {
        Text(choice.title(isRemoved: isRemoved))
      }
      .buttonStyle(.shadowBordered)
      .accessibilityIdentifier(HistoryAccessibilityID.settle(item.id, choice))
    }
  }
}

/// Shown at the top of a page while it has conflicts, and nothing otherwise.
struct ConflictBanner: View {
  let page: PageID
  @State private var list = ReadObserver<ConflictList>()
  @Environment(FolioServices.self) private var services
  @Environment(FolioNavigator.self) private var navigator

  private var count: Int { list.state.value?.items.count ?? 0 }

  var body: some View {
    // A stack, since the task of a view without content would never run.
    VStack(spacing: 0) {
      if count > 0 {
        ShadowCallout(
          Text("\(count) texts were changed on two devices", tableName: "History"),
          message: Text("The page shows one of each. The other was kept until you choose.", tableName: "History"), intent: .warning, systemImage: "arrow.triangle.branch",
          identifier: HistoryAccessibilityID.banner
        ) {
          Button {
            navigator.sheet = .conflicts(page)
          } label: {
            Text("Review…", tableName: "History")
          }
          .buttonStyle(.shadowBordered)
          .accessibilityIdentifier(HistoryAccessibilityID.bannerReview)
        }
      }
    }
    .task(id: page) {
      let page = page
      await list.run { services.workspace.observe(ConflictList.kinds) { reads in try ConflictList.load(on: page, in: reads) } }
    }
  }
}
