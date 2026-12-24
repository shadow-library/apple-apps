import Foundation
import ShadowCore

/// New ids for everything in a bundle, the same one wherever an old id is named. An id the bundle does not hold stays, so a copied page still links to the pages
/// around it.
public struct BundleIDs: Sendable {
  private var ids: [UUID: UUID] = [:]

  public init(of bundle: ContentBundle, _ makeID: () -> UUID) {
    self.init(renaming: bundle) { _ in makeID() }
  }

  /// Makes each new id from the old one, so that two devices that copy the same content on their own can give the same thing the same id.
  public init(renaming bundle: ContentBundle, _ rename: (UUID) -> UUID) {
    func add(_ id: UUID) { ids[id] = rename(id) }
    for content in bundle.pages.values.sorted(by: { $0.page.id < $1.page.id }) {
      add(content.page.id.uuid)
      for block in content.blocks.ordered { add(block.uuid) }
      for property in content.database?.properties ?? [] { add(property.id.uuid) }
      for option in content.database?.options ?? [] { add(option.id.uuid) }
      for view in content.database?.views ?? [] { add(view.id.uuid) }
    }
    for template in bundle.templates { add(template.id.uuid) }
  }

  /// Gives one page the id asked for, as a recurring template does so that two devices make the same page.
  public mutating func assign(_ id: PageID, to page: PageID) { ids[page.uuid] = id.uuid }

  public func callAsFunction<Scope>(_ id: FolioID<Scope>) -> FolioID<Scope> { FolioID(ids[id.uuid] ?? id.uuid) }
}

extension ContentBundle {
  /// The same content under new ids, every reference inside it following. Tags keep theirs: a tag belongs to the workspace, not to a page.
  public func renamed(_ ids: BundleIDs) -> ContentBundle {
    ContentBundle(
      roots: roots.map { ids($0) }, pages: Dictionary(uniqueKeysWithValues: pages.values.map { (ids($0.page.id), $0.renamed(ids)) }), tags: tags,
      templates: templates.map { $0.renamed(ids) })
  }

  public func renamed(_ makeID: () -> UUID) -> ContentBundle { renamed(BundleIDs(of: self, makeID)) }
}

extension PageContent {
  func renamed(_ ids: BundleIDs) -> PageContent {
    PageContent(
      page.renamed(ids), blocks: blocks.renamed(ids), tags: tags,
      cells: Dictionary(uniqueKeysWithValues: cells.map { (ids($0.key), $0.value.renamed(ids)) }),
      database: database.map { database in
        DatabaseContent(
          properties: database.properties.map { $0.renamed(ids) }, options: database.options.map { $0.renamed(ids) }, views: database.views.map { $0.renamed(ids) })
      })
  }
}

extension PageContainer {
  func renamed(_ ids: BundleIDs) -> PageContainer {
    switch self {
    case .workspace: .workspace
    case .page(let id): .page(ids(id))
    case .database(let id): .database(ids(id))
    case .template(let id): .template(ids(id))
    }
  }
}

extension PageRecord {
  /// The page under another id and in another place, with everything it was made with.
  public func copy(id: PageID, place: PagePlace? = nil, createdAt: Int64? = nil) -> PageRecord {
    var copy = PageRecord(
      id: id, variant: variant.known ?? .page, createdAt: createdAt ?? self.createdAt, title: title, icon: icon, cover: cover, place: place ?? self.place, summary: summary,
      editedAt: createdAt ?? editedAt, layout: layout)
    copy.isLocked = isLocked
    copy.favorite = favorite
    copy.trashedAt = trashedAt
    return copy
  }

  func renamed(_ ids: BundleIDs) -> PageRecord {
    var copy = copy(id: ids(id), place: PagePlace(place.container.renamed(ids), rank: place.rank))
    if let template = layout.defaultTemplate { copy.layout.defaultTemplate = ids(template) }
    return copy
  }
}

extension InlineTarget {
  func renamed(_ ids: BundleIDs) -> InlineTarget {
    switch self {
    case .page(let page): .page(ids(page))
    case .block(let page, let block): .block(ids(page), ids(block))
    case .url, .date: self
    }
  }
}

extension RichText {
  func renamed(_ ids: BundleIDs) -> RichText { mappingTargets { $0.renamed(ids) } }
}

extension BlockTree {
  func renamed(_ ids: BundleIDs) -> BlockTree {
    func rename(_ branch: BlockBranch) -> BlockBranch { BlockBranch(branch.block.renamed(ids), branch.children.map(rename)) }
    return BlockTree(ids(page), branches.map(rename))
  }
}

extension Block {
  func renamed(_ ids: BundleIDs) -> Block {
    var block = copy(id: ids(id))
    block.text = text.renamed(ids)
    if !attributes.caption.isEmpty { block.attributes.caption = attributes.caption.renamed(ids) }
    if attributes.members["cells"] != nil { block.attributes.cells = attributes.cells.mapValues { $0.renamed(ids) } }
    if let page = attributes.page { block.attributes.page = ids(page) }
    if let view = attributes.view { block.attributes.view = ids(view) }
    if let template = attributes.template { block.attributes.template = ids(template) }
    return block
  }
}

extension FieldKey {
  func renamed(_ ids: BundleIDs) -> FieldKey {
    guard case .property(let id) = self else { return self }
    return .property(ids(id))
  }
}

extension CellValue {
  func renamed(_ ids: BundleIDs) -> CellValue {
    switch self {
    case .text(let text): .text(text.renamed(ids))
    case .option(let id): .option(ids(id))
    case .options(let list): .options(list.map { ids($0) })
    case .relation(let pages): .relation(pages.map { ids($0) })
    default: self
    }
  }
}

extension PropertyRecord {
  func renamed(_ ids: BundleIDs) -> PropertyRecord {
    var copy = PropertyRecord(id: ids(id), database: ids(database), name: name, type: type.known ?? .text, config: config, rank: rank)
    copy.type = type
    if let database = config.relatedDatabase { copy.config.relatedDatabase = ids(database) }
    if let property = config.mirrors { copy.config.mirrors = ids(property) }
    if let property = config.rollupRelation { copy.config.rollupRelation = ids(property) }
    if let field = config.rollupField { copy.config.rollupField = field.renamed(ids) }
    if !config.formula.isEmpty { copy.config.formula = Self.renaming(config.formula, ids) }
    return copy
  }

  /// A formula names properties by id, and an id is never part of anything else in it.
  private static func renaming(_ formula: String, _ ids: BundleIDs) -> String {
    formula.replacing(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/) { match in PropertyID(String(match.output)).map { ids($0).text } ?? String(match.output) }
  }
}

extension OptionRecord {
  func renamed(_ ids: BundleIDs) -> OptionRecord { OptionRecord(id: ids(id), property: ids(property), name: name, color: color, group: group, rank: rank) }
}

extension FilterNode {
  func renamed(_ ids: BundleIDs) -> FilterNode {
    switch self {
    case .all(let nodes): .all(nodes.map { $0.renamed(ids) })
    case .any(let nodes): .any(nodes.map { $0.renamed(ids) })
    case .condition(let condition):
      switch condition.operand {
      case .options(let options): .condition(FilterCondition(condition.field.renamed(ids), condition.comparison, .options(options.map { ids($0) })))
      case .pages(let pages): .condition(FilterCondition(condition.field.renamed(ids), condition.comparison, .pages(pages.map { ids($0) })))
      default: .condition(FilterCondition(condition.field.renamed(ids), condition.comparison, condition.operand))
      }
    }
  }
}

extension ViewRecord {
  func renamed(_ ids: BundleIDs) -> ViewRecord {
    var copy = ViewRecord(
      id: ids(id), database: ids(database), name: name, layout: layout.known ?? .table, filter: filter?.renamed(ids),
      sorts: sorts.map { SortRule($0.field.renamed(ids), ascending: $0.isAscending) },
      columns: columns.map { ViewColumn($0.field.renamed(ids), visible: $0.isVisible, width: $0.width) }, options: options, rank: rank)
    copy.layout = layout
    if var grouping {
      grouping.field = grouping.field.renamed(ids)
      grouping.hidden = grouping.hidden.map { name in OptionID(name).map { ids($0).text } ?? name }
      copy.grouping = grouping
    }
    if case .files(let property) = options.preview { copy.options.preview = .files(ids(property)) }
    if let field = options.dateField { copy.options.dateField = field.renamed(ids) }
    if let field = options.endField { copy.options.endField = field.renamed(ids) }
    let calculations = options.calculations
    if !calculations.isEmpty { copy.options.calculations = Dictionary(uniqueKeysWithValues: calculations.map { ($0.key.renamed(ids), $0.value) }) }
    return copy
  }
}

extension TemplateRecord {
  func renamed(_ ids: BundleIDs) -> TemplateRecord {
    var copy = TemplateRecord(
      id: ids(id), variant: variant.known ?? .page, root: ids(root), database: database.map { ids($0) }, name: name, icon: icon, summary: summary, form: form,
      recurrence: recurrence, destination: destination.map { ids($0) }, rank: rank)
    if case .unknown = variant { copy.recurrence = nil }
    return copy
  }
}
