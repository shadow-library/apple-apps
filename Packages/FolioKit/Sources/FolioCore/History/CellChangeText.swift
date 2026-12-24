import Foundation

/// What became of one of a row's values, in the owner's words.
public struct CellChangeText: Equatable, Sendable, Identifiable {
  public let id: PropertyID
  /// The property's name now; nil for one that was deleted.
  public let name: String?
  /// Both as the type the property has now, whatever it was then. Empty for no value.
  public let before: String
  public let after: String

  /// In the order the database has its properties in. `untitled` is what a page without a title is called.
  public static func load(
    _ changes: [CellChange], locale: Locale, yes: String, no: String, untitled: String, in reads: IndexReads
  ) throws(FolioError) -> [CellChangeText] {
    var texts = [(rank: Rank?, text: CellChangeText)]()
    for change in changes {
      let property = try reads.property(change.property)
      let options = try reads.options(of: change.property)
      var titles = [PageID: String]()
      for case .relation(let pages) in [change.before, change.after] {
        for page in pages where titles[page] == nil { titles[page] = try reads.page(page)?.title }
      }
      let names = ValueNames(
        options: Dictionary(options.enumerated().map { ($1.id, (name: $1.name, position: $0)) }) { first, _ in first },
        pages: titles)
      let text = ValueText(names: names, locale: locale, yes: yes, no: no, untitled: untitled)
      let type = property?.type.known ?? .text
      func words(_ cell: CellValue?) -> String {
        let value = CellConversion.value(of: cell, as: type, options: options) { titles[$0].map { $0.isEmpty ? untitled : $0 } }
        return text.string(for: value, as: property.map { NumberFormat($0.config) } ?? .plain)
      }
      texts.append((property?.rank, CellChangeText(id: change.property, name: property?.name, before: words(change.before), after: words(change.after))))
    }
    return texts.sorted { ($0.rank == nil ? 1 : 0, $0.rank ?? .first, $0.text.id) < ($1.rank == nil ? 1 : 0, $1.rank ?? .first, $1.text.id) }.map(\.text)
  }
}
