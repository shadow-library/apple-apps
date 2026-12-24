import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Everything above the body of a page.
struct PageHeaderView: View {
  enum Style: Equatable {
    /// Scrolls away with the text below it.
    case page
    /// Stays above a body that scrolls by itself, so it takes little room.
    case bar
  }

  let model: PageModel
  let contents: PageContents
  var style = Style.page
  @FocusState private var isTitleFocused: Bool
  @FocusState private var isSummaryFocused: Bool
  @State private var isAddingSummary = false
  @State private var isChoosingIcon = false
  @State private var isHovering = false

  private var header: PageHeader { contents.header }
  private var page: PageRecord { header.page }
  private var isEditable: Bool { header.isEditable }

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      PageBanners(model: model, contents: contents)
      if let cover = page.cover { PageCoverView(model: model, cover: cover, isEditable: isEditable) }
      VStack(alignment: .leading, spacing: Spacing.space1) {
        if !header.path.isEmpty { PageBreadcrumb(path: header.path) }
        switch style {
        case .page: heading
        case .bar: compactHeading
        }
      }
      if showsSummary { summary }
      details
    }
    .padding(.top, Spacing.space4)
    .coordinateSpace(.named(Self.space))
    .contentShape(Rectangle())
    .onHover { isHovering = $0 }
    .onChange(of: isSummaryFocused) { _, isFocused in
      if isFocused { model.leaveText() } else { finishSummary() }
    }
    .onChange(of: model.summary.replacements) { isAddingSummary = false }
    .onChange(of: model.summaryRequests) { addSummary() }
  }

  private nonisolated static let space = "folio.page.header"

  // The icon and the title

  private var heading: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      HStack(alignment: .bottom, spacing: Spacing.space2) {
        if page.icon != nil { icon(side: 52) }
        if isEditable { additions }
      }
      .popover(isPresented: $isChoosingIcon) { picker }
      .iconPictures()
      title(.largeTitle)
    }
  }

  private var compactHeading: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
      icon(side: 28).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Spacing.space2 }.popover(isPresented: $isChoosingIcon) { picker }.iconPictures()
      title(.title2)
    }
  }

  private func title(_ font: ShadowTextStyle) -> some View {
    PageTitleField(model: model, design: page.layout.font.titleDesign, isEditable: isEditable, style: font, isFocused: $isTitleFocused)
      .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).maxY }, action: { model.titleEnd = $0 })
  }

  @ViewBuilder
  private func icon(side: CGFloat) -> some View {
    let picture = PageIconView(icon: page.icon, variant: page.variant.known ?? .page, side: side)
    if isEditable {
      Button {
        isChoosingIcon = true
      } label: {
        picture.frame(minWidth: IconButton.side, minHeight: IconButton.side).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(Text("Change Icon", tableName: "Page"))
      .accessibilityLabel(Text("Change Icon", tableName: "Page"))
      .accessibilityIdentifier(PageAccessibilityID.icon)
    } else {
      picture
    }
  }

  private var picker: some View {
    IconPicker(selection: Binding(get: { model.contents.state.value??.header.page.icon }, set: { model.setIcon($0) }))
      // On an iPhone it is a sheet, which the bar at its top closes.
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
  }

  // What can be added

  @ViewBuilder
  private var additions: some View {
    let isShown = isHovering || isTitleFocused || isChoosingIcon
    if ShadowDensity.current == .compact || isShown {
      ShadowFlowLayout(spacing: Spacing.space1, lineSpacing: Spacing.space1) {
        if page.icon == nil { addition(Text("Add Icon", tableName: "Page"), "face.smiling", PageAccessibilityID.addIcon) { isChoosingIcon = true } }
        if page.cover == nil { coverAddition }
        if !showsSummary { addition(Text("Add Summary", tableName: "Page"), "text.alignleft", PageAccessibilityID.addSummary, addSummary) }
      }
      .opacity(isShown ? 1 : 0)
      .shadowAnimation(.fast, value: isShown)
    }
  }

  private func addition(_ title: Text, _ systemImage: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { additionLabel(title, systemImage) }
      .buttonStyle(.shadowPlain)
      .controlSize(.small)
      .accessibilityIdentifier(identifier)
  }

  private var coverAddition: some View {
    Menu {
      CoverMenuItems(model: model, cover: nil)
    } label: {
      additionLabel(Text("Add Cover", tableName: "Page"), "photo")
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .buttonStyle(.shadowPlain)
    .controlSize(.small)
    .fixedSize()
    .accessibilityIdentifier(PageAccessibilityID.addCover)
  }

  private func additionLabel(_ title: Text, _ systemImage: String) -> some View {
    Label {
      title.lineLimit(1)
    } icon: {
      Image(systemName: systemImage)
    }
    .foregroundStyle(ShadowColor.textSecondary)
  }

  // The summary

  private var showsSummary: Bool { isAddingSummary || isSummaryFocused || !model.summary.text.isEmpty }

  @ViewBuilder
  private var summary: some View {
    if isEditable {
      TextField(
        text: Binding(get: { model.summary.text }, set: { model.summary.type($0) }),
        prompt: Text("A line or two about this page", tableName: "Page").foregroundStyle(ShadowColor.textPlaceholder), axis: .vertical
      ) {
        Text("Summary", tableName: "Page")
      }
      .textFieldStyle(.plain)
      .shadowFont(.body)
      .foregroundStyle(ShadowColor.textSecondary)
      .focused($isSummaryFocused)
      .accessibilityIdentifier(PageAccessibilityID.summary)
    } else if !model.summary.text.isEmpty {
      Text(verbatim: model.summary.text).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary).textSelection(.enabled)
        .accessibilityIdentifier(PageAccessibilityID.summary)
    }
  }

  private func addSummary() {
    guard isEditable else { return }
    isAddingSummary = true
    Task {
      // The field takes the caret once it is there.
      await Task.yield()
      isSummaryFocused = true
    }
  }

  private func finishSummary() {
    isAddingSummary = false
    model.summary.endEditing()
  }

  // Tags and properties

  @ViewBuilder
  private var details: some View {
    if header.standing.isTrashed {
      if !header.tags.isEmpty {
        ShadowFlowLayout(spacing: Spacing.space1, lineSpacing: Spacing.space1) { ForEach(header.tags) { ColorChip(title: $0.name, color: $0.color) } }
      }
    } else {
      PageTagsField(page: model.page)
      if header.database != nil { RowPropertiesPanel(row: model.page) }
    }
  }
}
