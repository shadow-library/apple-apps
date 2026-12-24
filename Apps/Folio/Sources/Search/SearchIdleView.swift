import ShadowDesignSystem
import SwiftUI

/// Before anything is asked for: what was looked for lately, and what the field understands.
struct SearchIdleView: View {
  let recents: RecentSearches
  let search: (String) -> Void
  let insert: (SearchTip) -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space6) {
        if !recents.texts.isEmpty { recentSearches }
        SearchTips(insert: insert)
      }
      .padding(Spacing.space4)
      .frame(maxWidth: SearchLayout.width)
      .frame(maxWidth: .infinity)
    }
  }

  private var recentSearches: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      HStack {
        ShadowSectionHeader(Text("Recent searches", tableName: "Search"))
        Spacer(minLength: Spacing.space2)
        Button {
          recents.clear()
        } label: {
          Text("Clear", tableName: "Search")
        }
        .buttonStyle(.shadowPlain)
        .controlSize(.small)
        .accessibilityLabel(Text("Clear recent searches", tableName: "Search"))
        .accessibilityIdentifier(SearchAccessibilityID.recentClear)
      }
      ForEach(recents.texts, id: \.self) { text in
        HStack(spacing: 0) {
          Button {
            search(text)
          } label: {
            HStack(spacing: Spacing.space2) {
              Image(systemName: "clock").foregroundStyle(ShadowColor.textTertiary).accessibilityHidden(true)
              Text(verbatim: text).foregroundStyle(ShadowColor.textPrimary).lineLimit(1)
              Spacer(minLength: 0)
            }
            .shadowFont(.body)
            .frame(maxWidth: .infinity, minHeight: ShadowMetrics.rowHeight)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier(SearchAccessibilityID.recent(text))
          IconButton(title: Text("Remove “\(text)”", tableName: "Search"), systemImage: "xmark", identifier: SearchAccessibilityID.forgetRecent(text)) { recents.forget(text) }
            .foregroundStyle(ShadowColor.textTertiary)
        }
      }
    }
  }
}

struct SearchTips: View {
  let insert: (SearchTip) -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ShadowSectionHeader(Text("Search tips", tableName: "Search"))
      ForEach(SearchTip.allCases) { tip in
        Button {
          insert(tip)
        } label: {
          row(tip)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Adds it to your search", tableName: "Search"))
        .accessibilityIdentifier(SearchAccessibilityID.tip(tip.rawValue))
      }
    }
  }

  private func row(_ tip: SearchTip) -> some View {
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space1)) : AnyLayout(HStackLayout(spacing: Spacing.space3))
    return layout {
      Text(verbatim: tip.example)
        .monospaced()
        .foregroundStyle(ShadowColor.accentText)
        .padding(.horizontal, Spacing.space2)
        .padding(.vertical, Spacing.space05)
        .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .frame(minWidth: 130, alignment: .leading)
      Text(tip.explanation).foregroundStyle(ShadowColor.textSecondary).multilineTextAlignment(.leading)
      if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
    }
    .shadowFont(.subheadline)
    .frame(maxWidth: .infinity, minHeight: ShadowMetrics.rowHeight, alignment: .leading)
    .contentShape(Rectangle())
  }
}

/// Nothing matched: what could be taken away to find more, and how else to ask.
struct SearchNothingFound: View {
  let model: SearchModel

  var body: some View {
    ScrollView {
      VStack(spacing: Spacing.space6) {
        ShadowContentUnavailable(title, kind: .noResults, message: message, identifier: SearchAccessibilityID.empty) {
          VStack(spacing: Spacing.space2) {
            if model.choices.hasFilters {
              Button {
                model.choices.clearFilters()
              } label: {
                Text("Clear Filters", tableName: "Search")
              }
              .accessibilityIdentifier(SearchAccessibilityID.emptyClearFilters)
            }
            if model.choices.inside != nil {
              Button {
                model.choices.inside = nil
              } label: {
                Text("Search the Whole Workspace", tableName: "Search")
              }
              .accessibilityIdentifier(SearchAccessibilityID.emptyWholeWorkspace)
            }
          }
        }
        SearchTips { model.text = $0.added(to: model.text) }.padding(.horizontal, Spacing.space4)
      }
      .padding(.vertical, Spacing.space6)
      .frame(maxWidth: SearchLayout.width)
      .frame(maxWidth: .infinity)
    }
  }

  private var title: Text {
    let words = model.text.trimmingCharacters(in: .whitespaces)
    return words.isEmpty ? Text("No pages match", tableName: "Search") : Text("Nothing found for “\(words)”", tableName: "Search")
  }

  private var message: Text {
    if model.isPartial { return Text("The words are very short. Type more letters.", tableName: "Search") }
    return model.choices.hasFilters || model.choices.inside != nil
      ? Text("Your filters may leave out what you look for.", tableName: "Search") : Text("Check the spelling, or use fewer words.", tableName: "Search")
  }
}
