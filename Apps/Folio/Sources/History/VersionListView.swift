import FolioCore
import Foundation
import ShadowDesignSystem
import SwiftUI

/// The versions under the day each was kept on. Beside a preview a version is selected; alone in a narrow sheet it is opened.
struct VersionListView<Menu: View>: View {
  let model: HistoryModel
  let isWide: Bool
  let today: CivilDate
  @ViewBuilder let menu: (VersionSummary) -> Menu
  let delete: (VersionSummary) -> Void

  var body: some View {
    List(selection: isWide ? selection : .constant(nil)) {
      ForEach(VersionDay.days(of: model.versions, in: .current)) { day in
        Section {
          ForEach(day.versions) { version in
            row(version)
              .contextMenu { menu(version).shadowMenuContent() }
              #if os(iOS)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                  // Without the destructive role, which would take the row away before the question is answered.
                  Button {
                    delete(version)
                  } label: {
                    Label(title: { Text("Delete", tableName: "History") }, icon: { Image(systemName: "trash") })
                  }
                  .tint(ShadowColor.dangerSolid)
                  .accessibilityIdentifier(HistoryAccessibilityID.menuDelete)
                }
              #endif
          }
        } header: {
          Text(verbatim: DateText.day(day.day, today: today))
        }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    #if os(macOS)
      .onDeleteCommand { if let version = model.selected { delete(version) } }
    #endif
    .accessibilityIdentifier(HistoryAccessibilityID.list)
  }

  /// A list lets go of its selection when its empty part is clicked; the preview stays.
  private var selection: Binding<VersionID?> { Binding(get: { model.selection }, set: { if let chosen = $0 { model.selection = chosen } }) }

  @ViewBuilder
  private func row(_ version: VersionSummary) -> some View {
    if isWide {
      VersionRow(version: version, opens: false)
        .tag(version.id)
        #if os(iOS)
          .listRowBackground(model.selection == version.id ? ShadowColor.accentSoft : Color.clear)
        #endif
        .accessibilityIdentifier(HistoryAccessibilityID.version(version.id))
    } else {
      Button {
        model.selection = version.id
      } label: {
        VersionRow(version: version, opens: true)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(HistoryAccessibilityID.version(version.id))
    }
  }
}

private struct VersionRow: View {
  let version: VersionSummary
  let opens: Bool

  var body: some View {
    HStack(spacing: Spacing.space2) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        if let name = version.name {
          Label(title: { Text(verbatim: name).lineLimit(2) }, icon: { Image(systemName: "bookmark.fill").rowForeground(.accentText).accessibilityHidden(true) })
            .shadowFont(.headline)
          Text(verbatim: HistoryWords.time(version.date)).shadowFont(.subheadline)
        } else {
          Text(verbatim: HistoryWords.time(version.date)).shadowFont(.body)
          if let reason = HistoryWords.reason(of: version) { Text(verbatim: reason).shadowFont(.footnote).rowForeground(.textSecondary) }
        }
        Text(verbatim: HistoryWords.size(of: version)).shadowFont(.footnote).rowForeground(.textSecondary)
      }
      .rowForeground(.textPrimary)
      Spacer(minLength: 0)
      if opens { Image(systemName: "chevron.forward").shadowFont(.footnote).foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true) }
    }
    .padding(.vertical, Spacing.space1)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

extension View {
  /// The Mac fills the selected row with the accent color, and its words turn light with it.
  fileprivate func rowForeground(_ token: ShadowColorToken) -> some View {
    #if os(macOS)
      shadowSidebarRowForeground(token)
    #else
      foregroundStyle(token.color)
    #endif
  }
}
