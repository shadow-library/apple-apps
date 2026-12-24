import Foundation

/// Puts together the pages and databases of a built-in template or of the starter. Ids are asked for in the order things are added.
struct TemplateBuilder {
  let millis: Int64
  let makeID: () -> UUID
  private(set) var bundle = ContentBundle()
  private var ranks: [PageContainer: Rank] = [:]

  init(at millis: Int64, _ makeID: @escaping () -> UUID) {
    self.millis = millis
    self.makeID = makeID
  }

  func id<Scope>() -> FolioID<Scope> { FolioID(makeID()) }

  /// Adds a page whose id was made before, so that blocks can name it.
  mutating func add(
    _ id: PageID, _ title: String, icon: PageIcon? = nil, cover: FolioColor? = nil, variant: PageVariant = .page, in container: PageContainer, _ blocks: [BlockBranch] = [],
    cells: [PropertyID: CellValue] = [:], database: DatabaseContent? = nil
  ) {
    let rank = Rank.between(ranks[container], nil) ?? .first
    ranks[container] = rank
    let page = PageRecord(
      id: id, variant: variant, createdAt: millis, title: title, icon: icon, cover: cover.map { .color($0) }, place: PagePlace(container, rank: rank))
    bundle.pages[id] = PageContent(page, blocks: BlockTree(id, blocks), cells: cells, database: database)
    if case .workspace = container { bundle.roots.append(id) }
  }

  mutating func add(_ database: DatabaseBuilder, _ title: String, icon: PageIcon? = nil, in container: PageContainer) {
    add(database.id, title, icon: icon, variant: .database, in: container, database: database.content)
  }

  mutating func add(rows: [(title: String, cells: [PropertyID: CellValue])], to database: DatabaseBuilder) {
    for row in rows { add(id(), row.title, in: .database(database.id), cells: row.cells) }
  }

  mutating func add(_ template: TemplateRecord) { bundle.templates.append(template) }

  mutating func setDefault(_ template: TemplateID, forRowsOf database: PageID) { bundle.pages[database]?.page.layout.defaultTemplate = template }

  // Blocks, each with a new id.

  func block(_ type: BlockType, _ text: RichText = .empty, _ children: [BlockBranch] = [], _ change: (inout BlockAttributes) -> Void = { _ in }) -> BlockBranch {
    var attributes = BlockAttributes()
    change(&attributes)
    return BlockBranch(Block(id: id(), type, text, attributes: attributes), children)
  }

  func text(_ text: RichText = .empty) -> BlockBranch { block(.paragraph, text) }
  func heading(_ text: RichText) -> BlockBranch { block(.heading2, text) }
  func bullets(_ lines: RichText...) -> [BlockBranch] { lines.map { block(.bulleted, $0) } }
  func numbers(_ lines: RichText...) -> [BlockBranch] { lines.map { block(.numbered, $0) } }
  func todos(_ lines: RichText...) -> [BlockBranch] { lines.map { block(.todo, $0) } }

  func callout(_ symbol: String, _ color: FolioColor, _ text: RichText) -> BlockBranch {
    block(.callout, text) { attributes in
      attributes.icon = .symbol(symbol, color)
      attributes.color = color
    }
  }

  func section(_ condition: TemplateCondition, _ children: [BlockBranch]) -> BlockBranch { block(.conditional, .empty, children) { $0.condition = condition } }

  func columns(_ columns: [BlockBranch]...) -> BlockBranch { block(.columns, .empty, columns.map { block(.column, .empty, $0) }) }

  /// A table whose first row is its header.
  func table(_ rows: [[RichText]]) -> BlockBranch {
    let ids = (0..<(rows.map(\.count).max() ?? 0)).map { _ in makeID().uuidString.lowercased() }
    let lines = rows.map { row in block(.tableRow) { $0.cells = Dictionary(uniqueKeysWithValues: zip(ids, row)) } }
    return block(.table, .empty, lines) { attributes in
      attributes.tableColumns = ids.map { TableColumn(id: $0) }
      attributes.hasHeaderRow = true
    }
  }

  func link(to page: PageID) -> BlockBranch { block(.pageLink) { $0.page = page } }

  func view(_ view: ViewID?, of database: DatabaseBuilder) -> BlockBranch {
    block(.databaseView) { attributes in
      attributes.page = database.id
      attributes.view = view
    }
  }
}

/// A database's columns and views, in the order they are added.
struct DatabaseBuilder {
  let id: PageID
  private(set) var content = DatabaseContent()
  private let makeID: () -> UUID

  init(_ builder: TemplateBuilder) {
    id = builder.id()
    makeID = builder.makeID
  }

  mutating func property(_ name: String, _ type: PropertyType, _ change: (inout PropertyConfig) -> Void = { _ in }) -> PropertyID {
    var config = PropertyConfig()
    change(&config)
    let property = PropertyID(makeID())
    content.properties.append(PropertyRecord(id: property, database: id, name: name, type: type, config: config, rank: Rank.between(content.properties.last?.rank, nil) ?? .first))
    return property
  }

  mutating func choices(_ name: String, _ type: PropertyType, _ options: [(String, FolioColor, StatusGroup?)]) -> (property: PropertyID, options: [OptionID]) {
    let property = property(name, type)
    var rank: Rank?
    let made = options.map { name, color, group in
      let next = Rank.between(rank, nil) ?? .first
      rank = next
      return OptionRecord(id: OptionID(makeID()), property: property, name: name, color: color, group: group, rank: next)
    }
    content.options += made
    return (property, made.map(\.id))
  }

  @discardableResult
  mutating func view(
    _ name: String, _ layout: ViewLayout, by group: PropertyID? = nil, on date: PropertyID? = nil, sorted: [SortRule] = [], _ change: (inout ViewRecord) -> Void = { _ in }
  ) -> ViewID {
    var view = ViewRecord(
      id: ViewID(makeID()), database: id, name: name, layout: layout, sorts: sorted, grouping: group.map { GroupingRule(.property($0)) },
      columns: [ViewColumn(.title)] + content.properties.map { ViewColumn(.property($0.id)) }, rank: Rank.between(content.views.last?.rank, nil) ?? .first)
    view.options.dateField = date.map { .property($0) }
    change(&view)
    content.views.append(view)
    return view.id
  }
}

extension RichText {
  static func bold(_ text: String) -> RichText { RichText(text, InlineStyle(marks: .bold)) }
  static func italic(_ text: String) -> RichText { RichText(text, InlineStyle(marks: .italic)) }
  static func code(_ text: String) -> RichText { RichText(text, InlineStyle(marks: .code)) }
}
