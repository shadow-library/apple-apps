import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The pages that are going to be there, as they will stand in the sidebar.
struct ImportOutlineSection: View {
  let model: ImportModel

  var body: some View {
    if !model.lines.isEmpty {
      Section {
        ForEach(model.lines) { line in ImportOutlineRow(line: line, isOpen: model.openLines.contains(line.id)) { model.setOpen($0, line) } }
      } header: {
        ShadowSectionHeader(Text("Pages", tableName: "Import"))
      } footer: {
        if model.draft?.totals.rows ?? 0 > 0 { ShadowSectionFooter(Text("Rows of a database are counted, not listed.", tableName: "Import")) }
      }
    }
  }
}

private struct ImportOutlineRow: View {
  /// Deeper pages than this stand under each other, so that their titles keep some room.
  private static let indentedDepth = 6

  let line: ImportOutline.Line
  let isOpen: Bool
  let setOpen: (Bool) -> Void

  var body: some View {
    if line.hasChildren {
      Button {
        withAnimation(.shadow(.fast)) { setOpen(!isOpen) }
      } label: {
        content
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityValue(isOpen ? Text("Shown", tableName: "Import") : Text("Hidden", tableName: "Import"))
      .accessibilityIdentifier(ImportAccessibilityID.outline(line.id))
    } else {
      content.accessibilityElement(children: .combine).accessibilityIdentifier(ImportAccessibilityID.outline(line.id))
    }
  }

  private var content: some View {
    HStack(spacing: Spacing.space2) {
      PageIconView(icon: line.icon, variant: line.variant)
      Text(verbatim: PageWords.title(line.title)).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
      if line.variant == .database {
        Text(verbatim: ImportWords.rows(line.rows)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).layoutPriority(1)
      }
      Spacer(minLength: 0)
      if line.hasChildren { ImportChevron(isOpen: isOpen) }
    }
    .padding(.leading, CGFloat(min(line.depth, Self.indentedDepth)) * Spacing.space4)
    .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
    .contentShape(Rectangle())
  }
}
