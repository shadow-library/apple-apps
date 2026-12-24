import Foundation

/// Puts a scenario's pages together. Every id comes from a key and never from the order things are added in, so a change to one page leaves the ids of all others.
struct UITestBuilder {
  let scenario: FolioUITestScenario
  private(set) var bundle = ContentBundle()
  private var ranks: [PageContainer: Rank] = [:]

  init(_ scenario: FolioUITestScenario) {
    self.scenario = scenario
  }

  func body(_ page: String) -> UITestBody { UITestBody(scenario: scenario, page: page) }
  func inside(_ page: String) -> PageContainer { .page(scenario.id(page)) }

  /// Adds a page after the others of its container. `madeAt` counts days before `now`, and it was edited last `editedAt` hours before `now`.
  @discardableResult
  mutating func add(
    _ key: String, _ title: String, _ icon: PageIcon? = nil, variant: PageVariant = .page, in container: PageContainer = .workspace, madeAt days: Int, editedAt hours: Int,
    _ blocks: [BlockBranch] = [], tags: [String] = [], cells: [PropertyID: CellValue] = [:], database: DatabaseContent? = nil, _ change: (inout PageRecord) -> Void = { _ in }
  ) -> PageContent {
    let id: PageID = scenario.id(key)
    let rank = Rank.between(ranks[container], nil) ?? .first
    ranks[container] = rank
    var page = PageRecord(
      id: id, variant: variant, createdAt: Self.millis(hoursAgo: days * 24), title: title, icon: icon, place: PagePlace(container, rank: rank),
      editedAt: Self.millis(hoursAgo: hours))
    change(&page)
    let content = PageContent(page, blocks: BlockTree(id, blocks), tags: tags.map { scenario.id($0) }, cells: cells, database: database)
    bundle.pages[id] = content
    if case .workspace = container { bundle.roots.append(id) }
    return content
  }

  mutating func add(_ database: UITestDatabase, _ title: String, _ icon: PageIcon, editedAt hours: Int) {
    add(database.key, title, icon, variant: .database, madeAt: 60, editedAt: hours, database: database.content)
  }

  mutating func addTag(_ key: String, _ color: FolioColor) {
    let tag = TagRecord(id: scenario.id(key), name: key, color: color)
    bundle.tags[tag.id] = tag
  }

  mutating func add(_ template: TemplateRecord, titled title: String, _ blocks: [BlockBranch]) {
    bundle.templates.append(template)
    let page = PageRecord(
      id: template.root, createdAt: Self.millis(hoursAgo: 20 * 24), title: title, icon: template.icon, place: PagePlace(.template(template.id), rank: .first))
    bundle.pages[template.root] = PageContent(page, blocks: BlockTree(template.root, blocks))
  }

  static func millis(hoursAgo hours: Int) -> Int64 { Int64(FolioUITestScenario.now.timeIntervalSince1970 * 1000) - Int64(hours) * 3_600_000 }
}

/// The blocks of one page. A block's key is the page's and a name of its own, such as `home.intro`.
struct UITestBody {
  let scenario: FolioUITestScenario
  let page: String

  func block(
    _ name: String, _ type: BlockType, _ text: RichText = .empty, _ children: [BlockBranch] = [], checked: Bool = false,
    _ change: (inout BlockAttributes) -> Void = { _ in }
  ) -> BlockBranch {
    var attributes = BlockAttributes()
    change(&attributes)
    return BlockBranch(Block(id: scenario.id("\(page).\(name)"), type, text, attributes: attributes, isChecked: checked), children)
  }

  /// A table whose first row is its header. Its columns are `a`, `b` and so on, its rows `<name>.1` and so on.
  func table(_ name: String, _ rows: [[RichText]]) -> BlockBranch {
    let columns = ["a", "b", "c", "d"].prefix(rows.map(\.count).max() ?? 0)
    let lines = rows.enumerated().map { index, row in block("\(name).\(index + 1)", .tableRow) { $0.cells = Dictionary(uniqueKeysWithValues: zip(columns, row)) } }
    return block(name, .table, .empty, lines) { attributes in
      attributes.tableColumns = columns.map { TableColumn(id: $0) }
      attributes.hasHeaderRow = true
    }
  }

  func link(_ name: String, to page: String) -> BlockBranch { block(name, .pageLink) { $0.page = scenario.id(page) } }

  func view(_ name: String, _ view: String, of database: String) -> BlockBranch {
    block(name, .databaseView) { attributes in
      attributes.page = scenario.id(database)
      attributes.view = scenario.id("\(database).\(view)")
    }
  }

  func mention(_ page: String, _ title: String) -> RichText { RichText(title, InlineStyle(target: .page(scenario.id(page)))) }
  func date(_ day: CivilDate, _ text: String) -> RichText { RichText(text, InlineStyle(target: .date(DateValue(day)))) }
}

/// A database's columns and views, in the order they are added. A property's key is the database's and its own, such as `tasks.status`, an option's goes one further,
/// as in `tasks.status.done`, and a view's is `tasks.board`.
struct UITestDatabase {
  let scenario: FolioUITestScenario
  let key: String
  private(set) var content = DatabaseContent()

  init(_ key: String, in builder: UITestBuilder) {
    scenario = builder.scenario
    self.key = key
  }

  var id: PageID { scenario.id(key) }

  func field(_ property: String) -> FieldKey { .property(scenario.id("\(key).\(property)")) }
  func option(_ name: String, of property: String) -> OptionID { scenario.id("\(key).\(property).\(name)") }

  mutating func property(_ name: String, _ title: String, _ type: PropertyType, _ change: (inout PropertyConfig) -> Void = { _ in }) {
    var config = PropertyConfig()
    change(&config)
    content.properties.append(
      PropertyRecord(id: scenario.id("\(key).\(name)"), database: id, name: title, type: type, config: config, rank: Rank.between(content.properties.last?.rank, nil) ?? .first))
  }

  mutating func property(_ name: String, _ title: String, _ type: PropertyType, choices: [(key: String, name: String, color: FolioColor, group: StatusGroup?)]) {
    property(name, title, type)
    var rank: Rank?
    for choice in choices {
      let next = Rank.between(rank, nil) ?? .first
      rank = next
      content.options.append(
        OptionRecord(
          id: option(choice.key, of: name), property: scenario.id("\(key).\(name)"), name: choice.name, color: choice.color, group: choice.group, rank: next))
    }
  }

  /// `showing` lists the visible columns after the title; an empty list leaves them to the layout.
  mutating func view(_ name: String, _ title: String, _ layout: ViewLayout, showing: [String] = [], _ change: (inout ViewRecord) -> Void = { _ in }) {
    var view = ViewRecord(
      id: scenario.id("\(key).\(name)"), database: id, name: title, layout: layout, columns: showing.isEmpty ? [] : [ViewColumn(.title)] + showing.map { ViewColumn(field($0)) },
      rank: Rank.between(content.views.last?.rank, nil) ?? .first)
    change(&view)
    content.views.append(view)
  }
}
