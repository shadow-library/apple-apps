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

  init() {}

  var isEmpty: Bool { ids.isEmpty }

  /// Gives one page the id asked for, as a recurring template does so that two devices make the same page.
  public mutating func assign(_ id: PageID, to page: PageID) { ids[page.uuid] = id.uuid }

  /// The new id of one that gets one.
  subscript(_ id: UUID) -> UUID? {
    get { ids[id] }
    set { ids[id] = newValue }
  }

  public func callAsFunction<Scope>(_ id: FolioID<Scope>) -> FolioID<Scope> { FolioID(ids[id.uuid] ?? id.uuid) }

  /// Follows ids by their form in what a newer build wrote, whose meaning is not known here.
  func callAsFunction(_ json: JSONValue) -> JSONValue { json.mappingStrings { text in UUID(stored: .string(text)).flatMap { ids[$0]?.lowercasedString } ?? text } }

  func callAsFunction<Value>(_ kept: Kept<Value>) -> Kept<Value> { kept.isUnknown ? kept.mapping { self($0) } : kept }

  func callAsFunction(text json: JSONValue) -> JSONValue { RichText(stored: json).map { $0.renamed(self).stored } ?? self(json) }

  func callAsFunction<Value: OpenObject>(_ value: Value, _ change: (inout Value) -> Void = { _ in }) -> Value {
    var value = value
    change(&value)
    if !value.rest.isEmpty { value.rest = value.rest.mapping { self($0) } }
    return value
  }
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
    var content = PageContent(page.renamed(ids), blocks: blocks.renamed(ids), tags: tags, cells: cells.renamed(ids), database: database?.renamed(ids))
    for (id, rest) in blockRests { content.blockRests[ids(id)] = rest.mapping { ids($0) } }
    return content
  }
}

extension [PropertyID: CellValue] {
  func renamed(_ ids: BundleIDs) -> [PropertyID: CellValue] { Dictionary(uniqueKeysWithValues: map { (ids($0.key), $0.value.renamed(ids)) }) }
}

extension DatabaseContent {
  func renamed(_ ids: BundleIDs) -> DatabaseContent {
    DatabaseContent(properties: properties.map { $0.renamed(ids) }, options: options.map { $0.renamed(ids) }, views: views.map { $0.renamed(ids) })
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
    var copy = self
    copy.id = id
    if let place { copy.place = place }
    if let createdAt { (copy.createdAt, copy.editedAt) = (createdAt, createdAt) }
    return copy
  }

  func renamed(_ ids: BundleIDs) -> PageRecord {
    var copy = copy(id: ids(id), place: ids(place) { $0.container = $0.container.renamed(ids) })
    copy.keptIcon = ids(keptIcon)
    copy.keptCover = ids(keptCover)
    copy.layout.members = layout.members.mapValues { ids($0) }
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
  func renamed(_ ids: BundleIDs) -> RichText {
    mappingStyles { style in
      style.target = style.target?.renamed(ids)
      if !style.rest.isEmpty { style.rest = style.rest.mapping { ids($0) } }
    }
  }
}

extension BlockTree {
  func renamed(_ ids: BundleIDs) -> BlockTree {
    var renamed = BlockTree(ids(page))
    var open: [BlockID?] = [nil]
    while let parent = open.popLast() {
      let blocks = children(of: parent).compactMap { self[$0] }
      renamed.insert(blocks.map { BlockBranch($0.renamed(ids)) }, at: BlockPosition(parent: parent.map(ids.callAsFunction), index: 0))
      open += blocks.map(\.id)
    }
    return renamed
  }

  /// The same blocks in the same order, down to the ranks and to what was read of them. Two that get one id are one block, of which both were read.
  func renamedInPlace(_ ids: BundleIDs) -> BlockTree {
    var entries = [BlockID: PlacedBlock?]()
    for (id, entry) in placed { entries[ids(id)] = .some(PlacedBlock(entry.block.renamed(ids), parent: entry.parent.map { ids($0) }, rank: entry.rank)) }
    var tree = BlockTree(ids(page))
    tree.replace(entries)
    tree.setVersions(
      Dictionary(versions.map { (ids($0.key), $0.value) }) { $0.joined(with: $1) }, Dictionary(attributeVersions.map { (ids($0.key), $0.value) }) { $0.joined(with: $1) })
    return tree
  }
}

extension Block {
  func renamed(_ ids: BundleIDs) -> Block {
    var block = copy(id: ids(id))
    block.text = text.renamed(ids)
    block.attributes = attributes.renamed(ids)
    return block
  }
}

extension BlockAttributes {
  func renamed(_ ids: BundleIDs) -> BlockAttributes {
    var copy = self
    for (name, value) in members {
      copy.members[name] =
        switch name {
        case AttributeMember.caption: ids(text: value)
        case AttributeMember.cells: value.objectValue.map { cells in .object(cells.mapValues { ids(text: $0) }) } ?? ids(value)
        default: ids(value)
        }
    }
    return copy
  }
}

extension FieldKey {
  func renamed(_ ids: BundleIDs) -> FieldKey {
    switch self {
    case .title, .created, .edited, .tags: self
    case .property(let id): .property(ids(id))
    case .unknown(let json): .unknown(ids(json))
    }
  }
}

extension CellValue {
  func renamed(_ ids: BundleIDs) -> CellValue {
    switch self {
    case .text(let text): .text(text.renamed(ids))
    case .option(let id): .option(ids(id))
    case .options(let list): .options(list.map { ids($0) })
    case .relation(let pages): .relation(pages.map { ids($0) })
    case .files(let files): .files(files.map { ids($0) })
    case .unknown(let json): .unknown(ids(json))
    case .number, .date, .checkbox, .url, .email, .phone: self
    }
  }
}

extension PropertyRecord {
  func renamed(_ ids: BundleIDs) -> PropertyRecord {
    var copy = self
    copy.id = ids(id)
    copy.database = ids(database)
    copy.config.members = config.members.mapValues { ids($0) }
    if !config.formula.isEmpty { copy.config.formula = Self.renaming(config.formula, ids) }
    return copy
  }

  /// A formula names properties by id, and an id is never part of anything else in it.
  private static func renaming(_ formula: String, _ ids: BundleIDs) -> String {
    formula.replacing(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/) { match in PropertyID(String(match.output)).map { ids($0).text } ?? String(match.output) }
  }
}

extension OptionRecord {
  func renamed(_ ids: BundleIDs) -> OptionRecord {
    var copy = self
    copy.id = ids(id)
    copy.property = ids(property)
    return copy
  }
}

extension FilterNode {
  func renamed(_ ids: BundleIDs) -> FilterNode {
    switch self {
    case .all(let nodes): .all(nodes.map { $0.renamed(ids) })
    case .any(let nodes): .any(nodes.map { $0.renamed(ids) })
    case .unknown(let json): .unknown(ids(json))
    case .condition(let condition):
      .condition(
        ids(condition) { condition in
          condition.field = condition.field.renamed(ids)
          switch condition.operand {
          case .options(let options): condition.operand = .options(options.map { ids($0) })
          case .pages(let pages): condition.operand = .pages(pages.map { ids($0) })
          default: break
          }
        })
    }
  }
}

extension ViewRecord {
  func renamed(_ ids: BundleIDs) -> ViewRecord {
    var copy = self
    copy.id = ids(id)
    copy.database = ids(database)
    copy.filter = filter?.renamed(ids)
    copy.sorts = sorts.map { ids($0) { $0.field = $0.field.renamed(ids) } }
    copy.columns = columns.map { ids($0) { $0.field = $0.field.renamed(ids) } }
    copy.grouping = grouping.map { rule in
      ids(rule) { rule in
        rule.field = rule.field.renamed(ids)
        rule.hidden = rule.hidden.map { name in OptionID(name).map { ids($0).text } ?? name }
      }
    }
    copy.options.members = options.members.mapValues { ids($0) }
    return copy
  }
}

extension TemplateRecord {
  func renamed(_ ids: BundleIDs) -> TemplateRecord {
    var copy = self
    copy.id = ids(id)
    copy.root = ids(root)
    copy.keptIcon = ids(keptIcon)
    copy.database = database.map { ids($0) }
    copy.destination = destination.map { ids($0) }
    copy.form = form.map { ids($0) }
    copy.recurrence = recurrence.map { ids($0) }
    return copy
  }
}
