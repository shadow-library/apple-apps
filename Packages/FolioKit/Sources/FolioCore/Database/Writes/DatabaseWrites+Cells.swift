import Foundation
import ShadowCore
import ShadowStore

extension DatabaseWrites {
  func editRows<Value: Sendable>(_ body: @Sendable (inout CellWriter, inout WriteTransaction) throws -> Value) async throws(FolioError) -> (value: Value, patch: RowPatch) {
    try await edit { editing, transaction in
      var writer = CellWriter(editing)
      let value = try body(&writer, &transaction)
      try writer.finish(&transaction)
      return (value, writer.patch)
    }
  }

  /// Writes values into rows, each made to fit its property's type: number text becomes a number, an address gets its scheme, a relation to one page keeps the last
  /// one given. A value that says nothing in the type is refused, and with it the whole call.
  @discardableResult
  public func set(_ edits: [CellEdit]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in for edit in edits { try writer.set(edit.value, of: edit.field, in: edit.row, &transaction) } }.patch
  }

  /// One value for many rows; nil empties their cells.
  @discardableResult
  public func set(_ value: CellValue?, of field: FieldKey, in rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await set(rows.map { CellEdit($0, field, value) })
  }

  /// Reads typed words by the property's type and the owner's language. A select gets an option it does not have yet, a relation finds rows by their titles, and tags
  /// are named between commas.
  @discardableResult
  public func setText(_ text: String, of field: FieldKey, in rows: [PageID], locale: Locale) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      for row in rows {
        guard try writer.setText(text, of: field, in: row, locale: locale, &transaction) else {
          throw FolioError(.databaseInvalidValue, "The words do not fit \(field.text).")
        }
      }
    }.patch
  }

  /// Puts an option on every row, or takes it off when all of them have it. A select or status holds one, so another one gives way.
  @discardableResult
  public func toggleOption(_ option: OptionID, of property: PropertyID, in rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in try writer.setOption(option, of: property, in: rows, &transaction) }.patch
  }

  /// Puts an option on every row, or takes it off all of them, whichever had it before.
  @discardableResult
  public func setOption(_ option: OptionID, _ isOn: Bool, of property: PropertyID, in rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in try writer.setOption(option, isOn, of: property, in: rows, &transaction) }.patch
  }

  /// Makes an option, or takes the one of that name, and puts it on the rows.
  @discardableResult
  public func addOption(_ draft: OptionDraft, to property: PropertyID, choosingItIn rows: [PageID]) async throws(FolioError) -> (option: OptionID, patch: RowPatch) {
    let (option, patch) = try await editRows { writer, transaction in
      let (property, options) = try writer.editing.optionProperty(property)
      let option = try options.id(named: draft.name) ?? writer.addOption(draft, to: property, &transaction)
      try writer.setOption(option, true, of: property.id, in: rows, &transaction)
      return option
    }
    return (option, patch)
  }

  /// Adds a link between two rows or takes it away, from whichever side of a two-way relation.
  @discardableResult
  public func toggleLink(to page: PageID, of property: PropertyID, in row: PageID) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in try writer.setLink(page, of: property, in: row, &transaction) }.patch
  }

  /// Adds one link to every row, or takes it from all of them, and leaves their other links as they are.
  @discardableResult
  public func setLink(to page: PageID, _ isOn: Bool, of property: PropertyID, in rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in for row in rows { try writer.setLink(page, isOn, of: property, in: row, &transaction) } }.patch
  }

  /// Makes a row in the database a relation points to and links it.
  @discardableResult
  public func addLinkedRow(titled title: String, of property: PropertyID, in row: PageID) async throws(FolioError) -> (row: PageID, patch: RowPatch) {
    try await addLinkedRow(titled: title, of: property, in: [row])
  }

  /// Makes one row and links it to each of several, beside the links they have.
  @discardableResult
  public func addLinkedRow(titled title: String, of property: PropertyID, in rows: [PageID]) async throws(FolioError) -> (row: PageID, patch: RowPatch) {
    let (added, patch) = try await editRows { writer, transaction in
      guard let record = try writer.editing.reads.property(property), record.type == .relation, let related = record.config.relatedDatabase else {
        throw FolioError.absent(property.ref)
      }
      _ = try writer.editing.database(related)
      let last = try writer.editing.ranks(ofRowsIn: related).last?.rank
      let added = try writer.addRow(title, at: Rank.between(last, nil) ?? .first, to: related, &transaction)
      let presets = try RowPresets(nil, title: title, shape: writer.shape(of: related), moment: writer.editing.moment, in: writer.editing.reads)
      try writer.apply(presets, to: added, &transaction)
      for row in rows { try writer.setLink(added, true, of: property, in: row, &transaction) }
      return added
    }
    return (added, patch)
  }

  /// Changes the files each row holds, counted from what is in its own cell when it is written.
  @discardableResult
  public func editFiles(
    of property: PropertyID, in rows: [PageID], _ change: @Sendable ([FileReference]) -> [FileReference]
  ) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in
      for row in CellRules.unique(rows) {
        let held: [FileReference] = if case .files(let files)? = try writer.stored(property, in: row, transaction) { files } else { [] }
        try writer.set(.files(change(held)), of: .property(property), in: row, &transaction)
      }
    }.patch
  }

  @discardableResult
  public func setTag(_ tag: TagID, _ isOn: Bool, on rows: [PageID]) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in for row in rows { try writer.setTag(tag, isOn, on: row, &transaction) } }.patch
  }

  /// Puts back what a write changed, value by value, except where something was changed again since. Returns the patch that redoes it.
  @discardableResult
  public func undo(_ patch: RowPatch) async throws(FolioError) -> RowPatch {
    try await editRows { writer, transaction in try writer.takeBack(patch, &transaction) }.patch
  }
}
