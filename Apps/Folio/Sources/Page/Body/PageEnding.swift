import FolioCore
import ShadowDesignSystem
import SwiftUI

/// What follows the last block: a way to go on writing, ways to begin on an empty page, and what the page is connected to.
struct PageEnding: View {
  let model: PageModel
  let editor: PageEditorModel
  let contents: PageContents

  private var header: PageHeader { contents.header }
  private var apart: [PageSummary] { header.children.filter { !$0.isInBody }.map(\.page) }

  var body: some View {
    // Read so that the first word written, on whichever device, makes the ways to begin go.
    let _ = editor.revision
    let isBlank = model.isBlank
    VStack(alignment: .leading, spacing: Spacing.space6) {
      if header.isEditable {
        if isBlank { PageStart(model: model) }
        writeOn(isShort: isBlank || !apart.isEmpty)
      }
      if !apart.isEmpty { SubpageList(pages: apart) }
      if header.standing == .live { BacklinksSection(model: model, title: header.page.title, isBlank: isBlank) }
    }
  }

  private func writeOn(isShort: Bool) -> some View {
    Button {
      model.enterEnd()
    } label: {
      Color.clear.frame(maxWidth: .infinity).frame(height: isShort ? Self.shortRoom : Self.room).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Write at the end", tableName: "Page"))
    .accessibilityIdentifier(PageAccessibilityID.writeOn)
  }

  private static let room: CGFloat = 160
  private static let shortRoom: CGFloat = 64
}

/// The ways to begin an empty page.
private struct PageStart: View {
  let model: PageModel

  var body: some View {
    ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space2) {
      way(Text("Start Writing", tableName: "Page"), "text.cursor", PageAccessibilityID.startWriting) { model.enterText() }
      way(Text("Use a Template…", tableName: "Page"), "square.on.square.dashed", PageAccessibilityID.startTemplate) { model.useTemplate() }
      way(Text("Add a Database…", tableName: "Page"), "tablecells", PageAccessibilityID.startDatabase) { model.addDatabase() }
    }
    .padding(.top, Spacing.space4)
  }

  private func way(_ title: Text, _ systemImage: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label {
        title
      } icon: {
        Image(systemName: systemImage)
      }
    }
    .buttonStyle(.shadowBordered)
    .controlSize(.small)
    .accessibilityIdentifier(identifier)
  }
}

/// Pages inside this one that none of its blocks shows, so that none is out of sight.
private struct SubpageList: View {
  let pages: [PageSummary]
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      Text("Inside this page", tableName: "Page").shadowFont(.sectionHeader).foregroundStyle(ShadowColor.textSecondary).accessibilityAddTraits(.isHeader)
      ForEach(pages) { page in
        Button {
          window.navigator.push(.page(page.id))
        } label: {
          PageRowLabel(page: page)
        }
        .buttonStyle(.plain)
        .contextMenu { PageActionsMenu(page: page.id).shadowMenuContent() }
        .accessibilityIdentifier(PageAccessibilityID.subpage(page.id))
      }
    }
  }
}

/// A page as one line: its icon and its title.
struct PageRowLabel: View {
  let page: PageSummary
  var detail: Text?
  @State private var isHovering = false
  @ScaledMetric(relativeTo: .body) private var side: CGFloat = 20

  var body: some View {
    HStack(spacing: Spacing.space2) {
      PageIconView(icon: page.icon, variant: page.variant.known ?? .page, side: side)
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: PageTitle.shown(page)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
        if let detail { detail.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      }
      .lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, Spacing.space2)
    .frame(minHeight: ShadowMetrics.rowHeight)
    .background(isHovering ? ShadowColor.bgHover : Color.clear, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    .contentShape(Rectangle())
    .onHover { isHovering = $0 }
    .padding(.horizontal, -Spacing.space2)
  }
}
