/// A row keeps the values of a column that was deleted, and of a database it was taken out of, for when they come back. Until then no screen shows them, so
/// nothing that lists or finds content may name them.
enum ShownCells {
  /// A condition that holds for everything but such a value, for a column with the key of a block or a cell.
  static func clause(for source: String) -> String {
    let (cells, pages, properties) = (IndexTable.name(of: .cell), IndexTable.name(of: .page), IndexTable.name(of: .property))
    return """
      NOT EXISTS (
        SELECT 1 FROM \(cells) AS cell LEFT JOIN \(pages) AS row ON row.key = cell.owner LEFT JOIN \(properties) AS property ON property.key = cell.parent
        WHERE cell.key = \(source) AND row.owner IS NOT 'database:' || property.owner)
      """
  }
}
