import FolioCore
import ShadowDesignSystem
import SwiftUI

/// What does not come along as it is, a line for each kind that opens to the names of the files, and all of it for the clipboard.
struct ImportFindingsSections: View {
  private static let shownPlaces = 50

  let findings: [ImportFinding]
  var missing: [MissingAttachment] = []
  @State private var open: Set<ImportFinding.Kind> = []
  @State private var isMissingOpen = false
  @State private var isCopied = false

  var body: some View {
    if !missing.isEmpty {
      Section {
        ImportFoldedRow(
          symbol: "exclamationmark.triangle", title: ImportWords.missing(missing.count), detail: String(localized: "Their places in the pages stay.", table: "Import"),
          identifier: ImportAccessibilityID.missing, isOpen: $isMissingOpen)
        if isMissingOpen { names(missing.map { ImportFinding.Place(file: ImportWords.name(of: $0)) }) }
      }
    }
    ForEach(ImportFinding.Weight.allCases, id: \.self) { weight in
      let findings = findings.filter { $0.weight == weight }
      if !findings.isEmpty {
        Section {
          ForEach(findings) { finding in
            ImportFoldedRow(
              symbol: ImportWords.symbol(of: weight), title: ImportWords.title(of: finding), detail: ImportWords.explanation(of: finding.kind),
              identifier: ImportAccessibilityID.finding(finding.kind),
              isOpen: Binding(get: { open.contains(finding.kind) }, set: { if $0 { open.insert(finding.kind) } else { open.remove(finding.kind) } }))
            if open.contains(finding.kind) { names(finding.places) }
          }
        } header: {
          ShadowSectionHeader(ImportWords.heading(of: weight))
        }
      }
    }
    if !findings.isEmpty || !missing.isEmpty {
      Section {
        Button(action: copy) {
          Label {
            isCopied ? Text("Copied", tableName: "Import") : Text("Copy List", tableName: "Import")
          } icon: {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
          }
        }
        .buttonStyle(.shadowBordered)
        .accessibilityIdentifier(ImportAccessibilityID.copyList)
        .listRowSeparator(.hidden)
        .task(id: isCopied) {
          guard isCopied else { return }
          try? await Task.sleep(for: .seconds(2))
          if !Task.isCancelled { isCopied = false }
        }
      }
    }
  }

  @ViewBuilder
  private func names(_ places: [ImportFinding.Place]) -> some View {
    ForEach(Array(places.prefix(Self.shownPlaces).enumerated()), id: \.offset) { _, place in
      Text(verbatim: ImportWords.line(of: place))
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textSecondary)
        .textSelection(.enabled)
        .padding(.leading, Spacing.space8)
        .listRowSeparator(.hidden)
    }
    if places.count > Self.shownPlaces {
      Text("and \(places.count - Self.shownPlaces) more", tableName: "Import")
        .shadowFont(.footnote)
        .foregroundStyle(ShadowColor.textTertiary)
        .padding(.leading, Spacing.space8)
        .listRowSeparator(.hidden)
    }
  }

  private func copy() {
    Clipboard.copy(ImportWords.list(findings, missing: missing))
    isCopied = true
    AccessibilityNotification.Announcement(String(localized: "Copied", table: "Import")).post()
  }
}

/// A line that opens to more lines under it.
struct ImportFoldedRow: View {
  let symbol: String
  let title: String
  let detail: String
  let identifier: String
  @Binding var isOpen: Bool

  var body: some View {
    Button {
      withAnimation(.shadow(.fast)) { isOpen.toggle() }
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space3) {
        Image(systemName: symbol).foregroundStyle(ShadowColor.textSecondary).frame(minWidth: Spacing.space5).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text(verbatim: title).shadowFont(.body).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: detail).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        ImportChevron(isOpen: isOpen)
      }
      .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityValue(isOpen ? Text("Shown", tableName: "Import") : Text("Hidden", tableName: "Import"))
    .accessibilityIdentifier(identifier)
  }
}

struct ImportChevron: View {
  let isOpen: Bool
  @Environment(\.layoutDirection) private var direction

  var body: some View {
    Image(systemName: "chevron.forward")
      .shadowFont(.caption)
      .foregroundStyle(ShadowColor.textTertiary)
      .rotationEffect(.degrees(isOpen ? (direction == .rightToLeft ? -90 : 90) : 0))
      .accessibilityHidden(true)
  }
}
