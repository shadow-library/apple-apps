import FolioCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

#if os(macOS)
  import AppKit
#endif

struct SearchResultsList: View {
  let model: SearchModel
  let today: CivilDate
  let open: (SearchTarget, Bool) -> Void
  @Environment(FolioServices.self) private var services

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        summary
        ForEach(model.hits) { hit in
          SearchHitView(hit: hit, selection: model.selection, today: today, open: open)
        }
        if model.next != nil { footer }
      }
      .padding(.horizontal, Spacing.space2)
      .padding(.bottom, Spacing.space6)
      .frame(maxWidth: SearchLayout.width)
      .frame(maxWidth: .infinity)
    }
    .accessibilityIdentifier(SearchAccessibilityID.list)
  }

  private var summary: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text(verbatim: Self.count(model.total)).accessibilityIdentifier(SearchAccessibilityID.count)
      if model.isPartial {
        Text("Some pages may be missing. Type more letters to find them all.", tableName: "Search").accessibilityIdentifier(SearchAccessibilityID.partial)
      }
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .padding(.horizontal, Spacing.space2)
    .padding(.vertical, Spacing.space2)
  }

  /// Comes on screen when the last result does, and asks for the next ones then.
  @ViewBuilder
  private var footer: some View {
    if case .failed(let error) = model.more {
      HStack(spacing: Spacing.space3) {
        Text(verbatim: error.headline).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary)
        Spacer(minLength: 0)
        Button {
          Task { await model.loadMore(in: services.workspace) }
        } label: {
          Text("Try Again", tableName: "Search")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(SearchAccessibilityID.moreTryAgain)
      }
      .padding(Spacing.space2)
    } else {
      ProgressView()
        .controlSize(.small)
        .accessibilityLabel(Text("Loading more results", tableName: "Search"))
        .frame(maxWidth: .infinity, minHeight: ShadowMetrics.tapTarget)
        .task(id: model.nextPage) { await model.loadMore(in: services.workspace) }
        .accessibilityIdentifier(SearchAccessibilityID.more)
    }
  }

  nonisolated static func count(_ pages: Int) -> String { String(localized: "\(pages) pages found", table: "Search") }
}

/// A page with the places the words were found at, each of which opens the page there.
struct SearchHitView: View {
  let hit: SearchHit
  let selection: String?
  let today: CivilDate
  let open: (SearchTarget, Bool) -> Void
  @Environment(\.openWindow) private var openWindow
  @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      page.contextMenu { menu.shadowMenuContent() }
      ForEach(hit.matches) { match in
        let target = SearchTarget(page: hit.id, place: match.place)
        SearchResultButton(isSelected: selection == target.id, identifier: SearchAccessibilityID.match(target)) {
          open(target, ClickModifiers.asksForNewWindow)
        } label: {
          line(match).padding(.leading, Spacing.space6 + Spacing.space2)
        }
        .id(target.id)
        .contextMenu { menu.shadowMenuContent() }
      }
    }
    .padding(.vertical, Spacing.space1)
  }

  private var page: some View {
    let target = SearchTarget(page: hit.id, place: nil)
    return SearchResultButton(isSelected: selection == target.id, identifier: SearchAccessibilityID.hit(hit.id)) {
      open(target, ClickModifiers.asksForNewWindow)
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
        PageIconView(icon: hit.page.icon, variant: hit.page.variant.known ?? .page, side: Spacing.space6).alignmentGuide(.firstTextBaseline) { $0[.bottom] * 0.8 }
        VStack(alignment: .leading, spacing: Spacing.space05) {
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
              title.lineLimit(1)
              Spacer(minLength: Spacing.space2)
              details
            }
            VStack(alignment: .leading, spacing: Spacing.space05) {
              title.lineLimit(2)
              details
            }
          }
          if let path = SearchWords.path(hit.path) {
            Text(verbatim: path).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).lineLimit(1).truncationMode(.head)
          }
        }
      }
    }
    .id(target.id)
  }

  private var title: some View {
    Group {
      if hit.page.title.isEmpty { Text("Untitled", tableName: "Search") } else { Text(MatchText.attributed(hit.title)) }
    }
    .shadowFont(.headline)
    .foregroundStyle(hit.page.title.isEmpty ? ShadowColor.textSecondary : ShadowColor.textPrimary)
  }

  private var details: some View {
    HStack(spacing: Spacing.space2) {
      switch hit.standing {
      case .trashed:
        Label {
          Text("In the trash", tableName: "Search")
        } icon: {
          Image(systemName: "trash")
        }
      case .template:
        Label {
          Text("Template", tableName: "Search")
        } icon: {
          Image(systemName: "square.on.square.dashed")
        }
      case .live, .absent: EmptyView()
      }
      Text(verbatim: editedDay)
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .fixedSize()
    .accessibilityElement(children: .combine)
  }

  private var editedDay: String { DateText.day(CivilDate(Date(timeIntervalSince1970: Double(hit.editedAt) / 1000), in: .current), today: today) }

  private func line(_ match: SearchMatch) -> some View {
    let words = Text(MatchText.attributed(match.snippet)).foregroundStyle(ShadowColor.textPrimary)
    return Group {
      if let name = Self.name(of: match.place) {
        Text("\(Text(verbatim: name).foregroundStyle(ShadowColor.textSecondary)): \(words)", tableName: "Search")
      } else {
        words
      }
    }
    .shadowFont(.subheadline)
    .lineLimit(2)
    .multilineTextAlignment(.leading)
  }

  /// What the place is called when it is no text of the page's body.
  nonisolated static func name(of place: SearchMatch.Place) -> String? {
    switch place {
    case .block: nil
    case .summary: String(localized: "Description", table: "Search")
    case .cell(_, let name): name ?? String(localized: "Value", table: "Search")
    }
  }

  nonisolated static func label(of target: SearchTarget, in hit: SearchHit) -> String {
    guard let place = target.place, let match = hit.matches.first(where: { $0.place == place }) else { return SearchWords.title(of: hit.page) }
    return name(of: place).map { "\($0): \(match.snippet.text)" } ?? match.snippet.text
  }

  @ViewBuilder
  private var menu: some View {
    if hit.standing == .live { PageActionsMenu(page: hit.id) } else if supportsMultipleWindows { newWindowButton }
  }

  private var newWindowButton: some View {
    Button {
      openWindow(id: FolioApp.pageWindow, value: hit.destination)
    } label: {
      Text("Open in New Window", tableName: "Search")
    }
    .accessibilityIdentifier(SearchAccessibilityID.newWindowItem)
  }
}

private struct SearchResultButton<Label: View>: View {
  let isSelected: Bool
  let identifier: String
  let action: () -> Void
  @ViewBuilder let label: Label
  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      label
        .padding(.horizontal, Spacing.space2)
        .padding(.vertical, ShadowDensity.current == .touch ? Spacing.space2 : Spacing.space1)
        .frame(maxWidth: .infinity, minHeight: ShadowMetrics.rowHeight, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(identifier)
  }

  private var background: Color {
    if isSelected { return ShadowColor.accentSoft }
    return isHovered ? ShadowColor.bgHover : .clear
  }
}

/// Whether the click that is being handled asked for a window of its own, as Command-click does everywhere on the Mac.
enum ClickModifiers {
  static var asksForNewWindow: Bool {
    #if os(macOS)
      NSEvent.modifierFlags.contains(.command)
    #else
      false
    #endif
  }
}
