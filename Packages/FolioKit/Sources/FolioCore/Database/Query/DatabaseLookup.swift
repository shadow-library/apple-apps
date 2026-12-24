import ShadowCore

/// What the ids in a database's values stand for: options with their colors, pages, tags.
public struct DatabaseLookup: Sendable, Equatable {
  private let lists: [PropertyID: [OptionRecord]]
  private let options: [OptionID: OptionRecord]
  private let pages: [PageID: PageLabel]
  private let tags: [TagID: TagRecord]
  let names: ValueNames

  init(_ engine: DatabaseEngine) {
    lists = engine.root.shape.options.mapValues(\.records)
    options = Dictionary(engine.sheets.flatMap { $0.shape.options.values.flatMap(\.records) }.map { ($0.id, $0) }) { first, _ in first }
    pages = engine.labels
    tags = engine.tags
    names = engine.names
  }

  /// A property's choices in the owner's order.
  public func options(of property: PropertyID) -> [OptionRecord] { lists[property] ?? [] }
  /// Nil for one that was deleted.
  public func option(_ id: OptionID) -> OptionRecord? { options[id] }
  /// Nil for a page that is gone or in the trash.
  public func page(_ id: PageID) -> PageLabel? { pages[id] }
  public func tag(_ id: TagID) -> TagRecord? { tags[id] }
}
