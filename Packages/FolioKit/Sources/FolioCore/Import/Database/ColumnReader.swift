import Foundation

/// A column with its type and a value for each row that has one.
struct ReadColumn {
  enum Value: Hashable {
    case value(CellValue)
    /// The names of options.
    case options([String])
  }

  var name: String
  var type: PropertyType
  var config = PropertyConfig()
  var values: [Int: Value] = [:]
  /// Every option in the order of the rows, with the color a web page gives it.
  var options = [HTMLCell.Option]()
  /// When the rows were made or last edited, for a column that says so.
  var times: [Int: Int64] = [:]
}

/// Finds out what a column holds: what the export says of it, else what its words are.
struct ColumnReader {
  let isNotion: Bool
  let zone: TimeZone
  let dayOrder: ColumnTypeGuesser.DayOrder?
  let prefersDecimalComma: Bool
  let asText: String
  /// The database of a row, by the row's page.
  let database: (PageID) -> PageID?
  /// The page an address in the table's file means.
  let page: (String) -> PageID?
  let file: (String) -> FileReference?
  /// The one row of all databases but this one that has a title.
  let row: (String) -> PageID?

  private static let mostOptions = 200
  private static let longestOption = 100
  private static let created: Set<String> = ["created", "created time", "created at", "created on", "date created", "creation time"]
  private static let edited: Set<String> = [
    "last edited time", "last edited", "last edited at", "edited", "edited at", "edited time", "updated", "updated at", "last updated", "last updated time", "modified",
    "last modified", "date modified",
  ]

  private var options: ColumnTypeGuesser.Options {
    var options = ColumnTypeGuesser.Options()
    options.prefersDecimalComma = prefersDecimalComma
    options.dayOrder = dayOrder
    options.zone = zone
    return options
  }

  /// One column, and a second of text when some values are none of the first one's type.
  func read(_ column: HTMLTable.Column, _ cells: [ImportCell], isList: Bool = false, note: (ImportWarning.Kind) -> Void) -> [ReadColumn] {
    guard let type = column.type else { return unnamed(column.name, cells, isList: isList, note: note) }
    switch type {
    case .text: return [text(column.name, cells)]
    case .formula, .rollup:
      note(.computedValues)
      let guess = ColumnTypeGuesser.guess(cells.map(\.plain), options: options)
      return [.number, .date, .checkbox].contains(guess.type) ? [typedColumn(column.name, guess)] : [text(column.name, cells)]
    case .checkbox: return checkboxes(column.name, cells, note: note)
    case .select, .multiSelect, .status: return [choices(column.name, type, cells)]
    case .files: return files(column.name, cells) ?? [text(column.name, cells)]
    case .relation:
      if let relation = relation(column.name, cells.map(links)) { return [relation] }
      note(.relationAsText)
      return [text(column.name, cells.map(linked))]
    case .createdTime, .editedTime: return [times(column.name, type, cells) ?? guess(column.name, cells, note: note)]
    case .url: return typed(column.name, .url, cells, cells.map { Self.address(of: $0) ?? $0.plain }, note: note)
    case .number, .date, .email, .phone:
      return typed(column.name, type, cells, cells.map { $0.plain.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "@" } }.map(String.init), note: note)
    }
  }

  // Without a word from the export.

  private func unnamed(_ name: String, _ cells: [ImportCell], isList: Bool, note: (ImportWarning.Kind) -> Void) -> [ReadColumn] {
    if let found = linkedPages(name, cells, note: note) { return [found] }
    if let found = files(name, cells) { return found }
    if isNotion || isList, let relation = namedRows(name, cells) { return [relation] }
    let key = OptionList.key(name)
    if Self.created.contains(key), let times = times(name, .createdTime, cells) { return [times] }
    if Self.edited.contains(key), let times = times(name, .editedTime, cells) { return [times] }
    if cells.contains(where: { $0.rich?.isChecked != nil }) { return checkboxes(name, cells, note: note) }
    if isList, Self.isChoice(cells) { return [choices(name, .multiSelect, cells)] }
    return [guess(name, cells, note: note)]
  }

  /// Whether the entries of lists are few and short enough to choose from.
  private static func isChoice(_ cells: [ImportCell]) -> Bool {
    let names = Set(cells.flatMap { $0.entries ?? OptionList.names(in: $0.plain) })
    return names.count <= mostOptions && names.allSatisfy { $0.count <= longestOption }
  }

  private func guess(_ name: String, _ cells: [ImportCell], note: (ImportWarning.Kind) -> Void) -> ReadColumn {
    let texts = cells.map(\.plain)
    let guess = ColumnTypeGuesser.guess(texts, options: options)
    guard guess.type == .text else { return typedColumn(name, guess) }
    if dayOrder == nil, texts.first(where: { !$0.allSatisfy(\.isWhitespace) }).flatMap({ WrittenDate($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) != nil {
      var options = options
      options.dayOrder = .monthFirst
      if ColumnTypeGuesser.guess(texts, options: options).type == .date { note(.unclearDates) }
    }
    return text(name, cells)
  }

  // Each kind of column.

  private func typedColumn(_ name: String, _ reading: ColumnReading) -> ReadColumn {
    var column = ReadColumn(name: name, type: reading.type, config: reading.config)
    for (index, entry) in reading.entries.enumerated() {
      switch entry {
      case .value(let value): column.values[index] = .value(value)
      case .options(let names): column.values[index] = .options(names)
      case .empty, .unreadable: break
      }
    }
    column.options = reading.optionNames.map { HTMLCell.Option(name: $0) }
    return column
  }

  private func text(_ name: String, _ cells: [ImportCell]) -> ReadColumn {
    var column = ReadColumn(name: name, type: .text)
    for (index, cell) in cells.enumerated() where !cell.text.isBlank { column.values[index] = .value(.text(cell.text)) }
    return column
  }

  /// The type the export names, with the words of cells that are none of it in a column of their own.
  private func typed(_ name: String, _ type: PropertyType, _ cells: [ImportCell], _ texts: [String], note: (ImportWarning.Kind) -> Void) -> [ReadColumn] {
    let reading = ColumnTypeGuesser.read(texts, as: type, options: options)
    let filled = reading.entries.count { $0 != .empty }
    guard reading.unreadableCount > 0 else { return [typedColumn(name, reading)] }
    guard reading.unreadableCount < filled else {
      if type == .date { return [guess(name, cells, note: note)] }
      note(.valuesAsText)
      return [text(name, cells)]
    }
    note(.valuesAsText)
    return [typedColumn(name, reading), rest(name, cells, reading.entries.indices.filter { reading.entries[$0] == .unreadable })]
  }

  private func rest(_ name: String, _ cells: [ImportCell], _ indices: [Int]) -> ReadColumn {
    var column = ReadColumn(name: "\(name) (\(asText))", type: .text)
    for index in indices where !cells[index].text.isBlank { column.values[index] = .value(.text(cells[index].text)) }
    return column
  }

  private func checkboxes(_ name: String, _ cells: [ImportCell], note: (ImportWarning.Kind) -> Void) -> [ReadColumn] {
    let reading = ColumnTypeGuesser.read(cells.map { cell in cell.rich?.isChecked.map { $0 ? "yes" : "no" } ?? cell.plain }, as: .checkbox)
    guard reading.unreadableCount > 0 else { return [typedColumn(name, reading)] }
    return typed(name, .checkbox, cells, cells.map(\.plain), note: note)
  }

  private func choices(_ name: String, _ type: PropertyType, _ cells: [ImportCell]) -> ReadColumn {
    var column = ReadColumn(name: name, type: type)
    var seen = Set<String>()
    for (index, cell) in cells.enumerated() where !cell.isEmpty {
      var found = cell.rich?.options ?? []
      if found.isEmpty {
        found = (type == .multiSelect ? cell.entries?.map(OptionList.clean).filter { !$0.isEmpty } ?? OptionList.names(in: cell.plain) : [OptionList.clean(cell.plain)]).map {
          HTMLCell.Option(name: $0)
        }
      }
      for option in found where seen.insert(OptionList.key(option.name)).inserted { column.options.append(option) }
      if !found.isEmpty { column.values[index] = .options(found.map(\.name)) }
    }
    // More than one choice in a cell is more than a select can hold.
    if type != .multiSelect, column.values.values.contains(where: { if case .options(let names) = $0 { names.count > 1 } else { false } }) { column.type = .multiSelect }
    return column
  }

  /// When rows were made or edited, if every one says it to the minute. The dates become those of the pages.
  private func times(_ name: String, _ type: PropertyType, _ cells: [ImportCell]) -> ReadColumn? {
    var column = ReadColumn(name: name, type: type)
    for (index, cell) in cells.enumerated() {
      let words = String(cell.plain.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "@" })
      guard let value = WrittenDate.value(of: words, zone: zone) ?? unclearDate(words), let minute = value.startMinute, value.end == nil else { return nil }
      column.times[index] = value.start.millis(minute: minute, in: zone)
    }
    return cells.isEmpty ? nil : column
  }

  private func unclearDate(_ words: String) -> DateValue? { dayOrder.flatMap { WrittenDate(words)?.value($0 == .monthFirst ? .monthFirst : .dayFirst, zone: zone) } }

  // Links.

  /// The files a column names. A web address among them stays as words in a second column.
  func files(_ name: String, _ cells: [ImportCell]) -> [ReadColumn]? {
    var column = ReadColumn(name: name, type: .files)
    var second = ReadColumn(name: "\(name) (\(asText))", type: .text)
    for (index, cell) in cells.enumerated() where !cell.isEmpty {
      let own = cell.rich?.files ?? []
      guard let (found, others) = own.isEmpty ? LinkedNames.files(in: cell.plain, file) : (own, []) else { return nil }
      if !found.isEmpty { column.values[index] = .value(.files(found)) }
      if !others.isEmpty { second.values[index] = .value(.text(RichText(others.joined(separator: "\n")))) }
    }
    guard !column.values.isEmpty else { return nil }
    return second.values.isEmpty ? [column] : [column, second]
  }

  /// A page a cell names and, when it is not among the files, only its name.
  private struct Link {
    let title: String
    let page: PageID?
  }

  /// The links of a cell; nil when it holds other words too.
  private func links(_ cell: ImportCell) -> [Link]? {
    if cell.isEmpty { return [] }
    guard let rich = cell.rich else { return LinkedNames.pages(in: cell.plain).map { $0.map { Link(title: $0.title, page: page($0.address)) } } }
    var links = [Link]()
    for span in rich.text.spans {
      if case .page(let id) = span.style.target { links.append(Link(title: span.text, page: id)) } else if !span.text.allSatisfy({ $0.isWhitespace || $0 == "," }) { return nil }
    }
    return links.isEmpty ? nil : links
  }

  private func relation(_ name: String, _ cells: [[Link]?]) -> ReadColumn? {
    var column = ReadColumn(name: name, type: .relation)
    for (index, links) in cells.enumerated() {
      guard let links else { return nil }
      var seen = Set<PageID>()
      for link in links {
        guard let page = link.page, let database = database(page), column.config.relatedDatabase ?? database == database else { return nil }
        column.config.relatedDatabase = database
      }
      let pages = links.compactMap(\.page).filter { seen.insert($0).inserted }
      if !pages.isEmpty { column.values[index] = .value(.relation(pages)) }
    }
    return column.config.relatedDatabase == nil ? nil : column
  }

  /// A column in which every cell is a list of names with addresses.
  private func linkedPages(_ name: String, _ cells: [ImportCell], note: (ImportWarning.Kind) -> Void) -> ReadColumn? {
    var found = [[Link]?]()
    for cell in cells {
      guard let links = links(cell) else { return nil }
      found.append(links)
    }
    guard found.contains(where: { !($0 ?? []).isEmpty }) else { return nil }
    if let relation = relation(name, found) { return relation }
    note(.relationAsText)
    return text(name, cells.map(linked))
  }

  /// The words of a cell with links to those pages that came along, and without the addresses of files.
  private func linked(_ cell: ImportCell) -> ImportCell {
    guard cell.rich == nil, let links = links(cell), !links.isEmpty else { return cell }
    let spans = links.enumerated().flatMap { index, link in
      (index > 0 ? [InlineSpan(", ")] : []) + [InlineSpan(link.title, InlineStyle(target: link.page.map { .page($0) }))]
    }
    return ImportCell(HTMLCell(text: RichText(spans)))
  }

  /// Titles alone, as some exports write a relation: each must be that of one row, all in one database.
  private func namedRows(_ name: String, _ cells: [ImportCell]) -> ReadColumn? {
    var found = [[Link]?]()
    var pages = Set<PageID>()
    for cell in cells {
      guard cell.rich == nil else { return nil }
      let words = cell.plain.trimmingCharacters(in: .whitespacesAndNewlines)
      if words.isEmpty {
        found.append([])
        continue
      }
      guard words.utf8.count <= 4000 else { return nil }
      let titles = cell.entries ?? (row(words) == nil ? words.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } : [words])
      let links = titles.map { Link(title: $0, page: row($0)) }
      guard !links.contains(where: { $0.page == nil }) else { return nil }
      pages.formUnion(links.compactMap(\.page))
      found.append(links)
    }
    // One name alone can be the same by chance.
    return pages.count > 1 ? relation(name, found) : nil
  }

  /// The address a cell links to, which its words may give only in part.
  private static func address(of cell: ImportCell) -> String? {
    let addresses = (cell.rich?.text.spans ?? []).compactMap { span -> String? in if case .url(let url) = span.style.target { url } else { nil } }
    return Set(addresses).count == 1 ? addresses.first : nil
  }
}
