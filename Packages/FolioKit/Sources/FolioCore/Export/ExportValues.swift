import Foundation
import ShadowCore

/// Turns a database's values into the text of a table for reading.
struct ExportValues: Sendable {
  /// Colors options and tags as the app does.
  let isColored: Bool
  let locale: Locale
  let words: ExportWords
  /// Whether a page's name can lead to it.
  let hasPage: @Sendable (PageID) -> Bool
  /// The address of an attachment as the table's page names it.
  let file: @Sendable (FileReference) -> String?

  /// `stored` is the cell as it was typed, for the styles and links a value no longer has.
  func text(_ value: ComputedValue, in field: DatabaseField, _ lookup: DatabaseLookup, stored: CellValue? = nil) -> RichText {
    switch value {
    case .empty, .error: .empty
    case .text(let text): typed(text, field.form.type, stored)
    case .options(let ids): list(ids.compactMap(lookup.option).map { label($0.name, $0.color) }, isColored ? " " : ", ")
    case .tags(let ids): list(ids.compactMap(lookup.tag).map { label($0.name, $0.color) }, isColored ? " " : ", ")
    case .pages(let ids):
      list(
        ids.compactMap { id in
          lookup.page(id).map { page in InlineSpan(words.title(page.title), InlineStyle(target: hasPage(id) ? .page(id) : nil)) }
        })
    case .files(let files): list(files.map { InlineSpan($0.name.isEmpty ? words.untitled : $0.name, InlineStyle(target: file($0).map { .url($0) })) })
    case .number, .flag, .date, .list: RichText(plain(lookup).string(for: value, in: field))
    }
  }

  func plain(_ lookup: DatabaseLookup) -> ValueText { ValueText(lookup, locale: locale, yes: words.yes, no: words.no, untitled: words.untitled) }

  func name(of field: DatabaseField) -> String {
    switch field.key {
    case .title: words.name
    case .tags: words.tags
    case .created: words.created
    case .edited: words.edited
    case .property, .unknown: field.name
    }
  }

  private func label(_ name: String, _ color: FolioColor) -> InlineSpan { InlineSpan(name, InlineStyle(highlight: isColored ? color : nil)) }

  private func list(_ spans: [InlineSpan], _ separator: String = ", ") -> RichText {
    RichText(spans.filter { !$0.text.isEmpty }.enumerated().flatMap { index, span in index == 0 ? [span] : [InlineSpan(separator), span] })
  }

  private func typed(_ text: String, _ type: PropertyType?, _ stored: CellValue?) -> RichText {
    let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
    switch type {
    case .text: if case .text(let words) = stored { return words }
    case .url: if MarkupAddress.scheme(of: word) != nil, MarkupAddress.isAllowed(word) { return RichText(text, InlineStyle(target: .url(word))) }
    case .email: if word.contains("@"), !word.contains(where: \.isWhitespace) { return RichText(text, InlineStyle(target: .url("mailto:" + word))) }
    default: break
    }
    return RichText(text)
  }
}

/// A database as a table of a page.
struct ExportTableRow {
  let page: PageID
  let title: String
  let value: (FieldKey) -> ComputedValue
  let stored: (FieldKey) -> CellValue?
}

extension ExportValues {
  /// Blocks made for an export are written and forgotten, so all of them share one id.
  static let made = BlockID(derivedID("\(FolioCore.identifier).export.block", ""))

  static func block(_ type: BlockType, _ text: RichText = .empty, _ change: (inout BlockAttributes) -> Void = { _ in }) -> Block {
    var attributes = BlockAttributes()
    change(&attributes)
    return Block(id: made, type, text, attributes: attributes)
  }

  func cells(_ row: ExportTableRow, _ fields: [DatabaseField], _ lookup: DatabaseLookup) -> [RichText] {
    fields.map { field in
      if field.key == .title { return RichText(words.title(row.title), InlineStyle(target: hasPage(row.page) ? .page(row.page) : nil)) }
      return text(row.value(field.key), in: field, lookup, stored: row.stored(field.key))
    }
  }

  func table(_ fields: [DatabaseField], _ rows: [ExportTableRow], _ lookup: DatabaseLookup) -> BlockBranch {
    let columns = fields.indices.map { TableColumn(id: "c\($0 + 1)") }
    func line(_ cells: [RichText]) -> BlockBranch {
      BlockBranch(Self.block(.tableRow) { $0.cells = Dictionary(uniqueKeysWithValues: zip(columns.map(\.id), cells)) })
    }
    let head = Self.block(.table) { attributes in
      attributes.tableColumns = columns
      attributes.hasHeaderRow = true
    }
    return BlockBranch(head, [line(fields.map { RichText(name(of: $0)) })] + rows.map { line(cells($0, fields, lookup)) })
  }

  /// A view within a page: the way to its database, the rows it shows, and how many it has when it has more.
  func blocks(for view: ExportView) -> [BlockBranch] {
    let rows = view.rows.map { row in ExportTableRow(page: row.id, title: row.title, value: { row[$0] }, stored: { _ in nil }) }
    var blocks = [BlockBranch(Self.block(.pageLink) { $0.page = view.database }), table(view.fields, rows, view.lookup)]
    if view.total > view.rows.count { blocks.append(BlockBranch(Self.block(.paragraph, RichText(words.rows(view.rows.count, view.total))))) }
    return blocks
  }
}

extension ExportContent {
  func rows(of table: ExportTable) -> [ExportTableRow] {
    table.rows.map { id in
      ExportTableRow(
        page: id, title: pages[id]?.record.title ?? "", value: { table.value($0, of: id) },
        stored: { field in if case .property(let property) = field { table.cells[id]?[property] } else { nil } })
    }
  }
}
