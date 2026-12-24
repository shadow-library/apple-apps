import FolioCore
import Foundation
import QuickLook
import ShadowDesignSystem
import ShadowSync
import SwiftUI

/// A value to look at. It takes no input of its own except for links in a panel.
struct CellView: View {
  let value: ComputedValue
  let field: DatabaseField
  let lookup: DatabaseLookup
  var style = CellStyle.table(wraps: false)
  @Environment(FolioServices.self) private var services

  var body: some View {
    content
      .shadowFont(style == .card ? .footnote : .body)
      .foregroundStyle(ShadowColor.textPrimary)
      .frame(maxWidth: fills ? .infinity : nil, alignment: alignment)
  }

  @ViewBuilder
  private var content: some View {
    switch CellContent(value, field: field) {
    case .nothing: placeholder
    case .unsupported:
      note(Text("Not supported", tableName: "Database"), symbol: "questionmark.square.dashed")
    case .problem(let code): note(Text(ValueErrorWords.message(for: code)), symbol: "exclamationmark.triangle")
    case .check(let isOn): check(isOn)
    case .words(let words): text(words)
    case .number(let number):
      text(ValueText(shown: lookup).string(for: number, as: field.numberFormat)).monospacedDigit()
    case .date(let date): text(DateText.string(date, today: services.day.today))
    case .link(let words, let url): link(words, url)
    case .options(let ids): chips(ids.compactMap(lookup.option).map { Chip(id: $0.id.text, title: $0.name, color: $0.color) }, showsDot: field.form.type == .status)
    case .tags(let ids): chips(ids.compactMap(lookup.tag).map { Chip(id: $0.id.text, title: $0.name, color: $0.color) }, showsDot: false)
    case .pages(let ids): pages(ids)
    case .files(let files): FileCells(files: files, style: style)
    case .list(let values):
      let text = ValueText(shown: lookup)
      self.text(values.map { text.string(for: $0, in: field) }.filter { !$0.isEmpty }.formatted(.list(type: .and, width: .narrow)))
    }
  }

  @ViewBuilder
  private var placeholder: some View {
    if style == .panel {
      Text("Empty", tableName: "Database").foregroundStyle(ShadowColor.textTertiary).allowsHitTesting(false)
    } else {
      Text(verbatim: " ").accessibilityHidden(true).allowsHitTesting(false)
    }
  }

  private func text(_ words: String) -> some View {
    Text(verbatim: words).lineLimit(lineLimit).multilineTextAlignment(isTrailing ? .trailing : .leading).allowsHitTesting(false)
  }

  private func note(_ words: Text, symbol: String) -> some View {
    Label {
      words.lineLimit(lineLimit)
    } icon: {
      Image(systemName: symbol)
    }
    .foregroundStyle(ShadowColor.textSecondary)
    .allowsHitTesting(false)
  }

  /// On a card a lone check mark would not say what is checked.
  @ViewBuilder
  private func check(_ isOn: Bool) -> some View {
    let symbol = Image(systemName: isOn ? "checkmark.square.fill" : "square").foregroundStyle(isOn ? ShadowColor.accent : ShadowColor.textTertiary)
    Group {
      if style == .card {
        Label {
          Text(verbatim: DatabaseWords.name(of: field)).lineLimit(1)
        } icon: {
          symbol
        }
      } else {
        symbol.imageScale(.large)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: DatabaseWords.name(of: field)))
    .accessibilityValue(isOn ? Text("Checked", tableName: "Database") : Text("Unchecked", tableName: "Database"))
    .allowsHitTesting(false)
  }

  @ViewBuilder
  private func link(_ words: String, _ url: URL?) -> some View {
    if style == .panel, let url {
      Link(destination: url) { Text(verbatim: words).lineLimit(lineLimit).underline().multilineTextAlignment(.leading) }
        .foregroundStyle(ShadowColor.accentText)
        .accessibilityIdentifier(DatabaseAccessibilityID.cellLink)
    } else {
      text(words).foregroundStyle(ShadowColor.accentText)
    }
  }

  @ViewBuilder
  private func chips(_ chips: [Chip], showsDot: Bool) -> some View {
    if wraps {
      ShadowFlowLayout(spacing: Spacing.space1) { ForEach(chips) { ColorChip(title: $0.title, color: $0.color, showsDot: showsDot) } }.allowsHitTesting(false)
    } else {
      row(chips) { ColorChip(title: $0.title, color: $0.color, showsDot: showsDot) }
    }
  }

  @ViewBuilder
  private func pages(_ ids: [PageID]) -> some View {
    let items = ids.map { LinkedRowItem(id: $0, label: lookup.page($0)) }
    if style == .panel {
      ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space1) { ForEach(items) { LinkedRowLabel(item: $0, opens: true) } }
    } else if wraps {
      ShadowFlowLayout(spacing: Spacing.space2, lineSpacing: Spacing.space1) { ForEach(items) { LinkedRowLabel(item: $0, opens: false) } }.allowsHitTesting(false)
    } else {
      row(items) { LinkedRowLabel(item: $0, opens: false) }
    }
  }

  /// One line: a single item shortens its words, several keep theirs and run out of sight at the end.
  @ViewBuilder
  private func row<Item: Identifiable>(_ items: [Item], @ViewBuilder _ content: @escaping (Item) -> some View) -> some View {
    if items.count == 1, let item = items.first {
      content(item).allowsHitTesting(false)
    } else {
      HStack(spacing: Spacing.space1) { ForEach(items.prefix(Self.itemsOnALine)) { content($0) } }
        .fixedSize(horizontal: true, vertical: false)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .allowsHitTesting(false)
    }
  }

  private var wraps: Bool { style == .table(wraps: true) || style == .panel }
  private var lineLimit: Int? { wraps ? nil : 1 }
  private var fills: Bool { style != .card }
  private var isTrailing: Bool {
    guard case .table = style else { return false }
    return field.shape == .number
  }
  private var alignment: Alignment { isTrailing ? .trailing : .leading }

  private static let itemsOnALine = 12

  private struct Chip: Identifiable {
    let id: String
    let title: String
    let color: FolioColor
  }
}

struct LinkedRowItem: Identifiable {
  let id: PageID
  let label: PageLabel?
}

/// A related row with its icon.
struct LinkedRowLabel: View {
  let item: LinkedRowItem
  let opens: Bool
  @Environment(FolioNavigator.self) private var navigator

  var body: some View {
    if opens {
      Button {
        navigator.push(.page(item.id))
      } label: {
        label
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier(DatabaseAccessibilityID.cellPage(RowKey.make(item.id.uuid)))
    } else {
      label
    }
  }

  private var label: some View {
    HStack(spacing: Spacing.space1) {
      PageIconView(icon: item.label?.icon, variant: .page, side: Spacing.space4)
      Text(verbatim: DatabaseWords.title(of: item.label)).lineLimit(1).underline(opens, color: ShadowColor.borderStrong)
    }
    .contentShape(Rectangle())
  }
}

/// Pictures small, other files by name. In a panel each opens.
struct FileCells: View {
  let files: [FileReference]
  let style: CellStyle
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window
  @State private var preview: URL?

  var body: some View {
    if style == .panel {
      ShadowFlowLayout(spacing: Spacing.space2) {
        ForEach(files, id: \.self) { file in
          Button {
            open(file)
          } label: {
            FileChip(file: file, side: Spacing.space10)
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier(DatabaseAccessibilityID.cellFile(RowKey.make(file.blob.description)))
        }
      }
      .quickLookPreview($preview)
    } else {
      HStack(spacing: Spacing.space1) {
        ForEach(files.prefix(Self.shown), id: \.self) { FileChip(file: $0, side: Spacing.space5) }
        if files.count > Self.shown { Text(verbatim: "+\(files.count - Self.shown)").foregroundStyle(ShadowColor.textSecondary) }
      }
      .frame(minWidth: 0, maxWidth: style == .card ? nil : .infinity, alignment: .leading)
      .clipped()
      .allowsHitTesting(false)
    }
  }

  private func open(_ file: FileReference) {
    window.perform { [services] in preview = try await services.attachments.namedCopy(of: file) }
  }

  private static let shown = 4
}

struct FileChip: View {
  let file: FileReference
  let side: CGFloat

  var body: some View {
    Group {
      if FileIntake.isPicture(file) {
        AttachmentImage(file: file, side: side, fill: true).frame(width: side, height: side)
      } else {
        HStack(spacing: Spacing.space1) {
          Image(systemName: "doc").foregroundStyle(ShadowColor.textSecondary)
          Text(verbatim: file.name).lineLimit(1)
        }
        .padding(.horizontal, Spacing.space1)
        .frame(minHeight: side)
        .background(ShadowColor.surfaceWell)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: file.name.isEmpty ? String(localized: "Untitled", table: "Database") : file.name))
  }
}
