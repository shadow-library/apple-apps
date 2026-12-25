import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

/// A database's own records.
public struct DatabaseContent: Equatable, Sendable {
  public var properties: [PropertyRecord]
  public var options: [OptionRecord]
  public var views: [ViewRecord]

  public init(properties: [PropertyRecord] = [], options: [OptionRecord] = [], views: [ViewRecord] = []) {
    self.properties = properties
    self.options = options
    self.views = views
  }
}

/// What a newer build says of a block's text and place, which a `Block` has no room for.
struct BlockRest: Equatable, Sendable {
  var text: StoredRest
  var place: StoredRest

  var isEmpty: Bool { text.isEmpty && place.isEmpty }
  var stored: [JSONValue] { [.object(text.completing([:])), .object(place.completing([:]))] }

  func mapping(_ transform: (JSONValue) -> JSONValue) -> BlockRest { BlockRest(text: text.mapping(transform), place: place.mapping(transform)) }
}

public struct PageContent: Equatable, Sendable {
  public var page: PageRecord
  public var blocks: BlockTree
  /// Only of the blocks that have any.
  var blockRests: [BlockID: BlockRest] = [:]
  public var tags: [TagID]
  /// A row's values.
  public var cells: [PropertyID: CellValue]
  /// Set for a database.
  public var database: DatabaseContent?

  public init(_ page: PageRecord, blocks: BlockTree? = nil, tags: [TagID] = [], cells: [PropertyID: CellValue] = [:], database: DatabaseContent? = nil) {
    self.page = page
    self.blocks = blocks ?? BlockTree(page.id)
    self.tags = tags
    self.cells = cells
    self.database = database
  }
}

/// Pages with all that belongs to them, out of the store: what duplicating, templates, imports and exports hand to one another. An importer makes one from a file,
/// an exporter writes one to files, and a template is one with its variables filled in.
public struct ContentBundle: Equatable, Sendable {
  /// The outermost pages, in order.
  public var roots: [PageID]
  public var pages: [PageID: PageContent]
  public var tags: [TagID: TagRecord]
  /// Templates whose content is in `pages`.
  public var templates: [TemplateRecord]

  public init(roots: [PageID] = [], pages: [PageID: PageContent] = [:], tags: [TagID: TagRecord] = [:], templates: [TemplateRecord] = []) {
    self.roots = roots
    self.pages = pages
    self.tags = tags
    self.templates = templates
  }

  public var isEmpty: Bool { pages.isEmpty }

  /// The pages directly in a container, in order.
  public func pages(in container: PageContainer) -> [PageContent] {
    pages.values.filter { $0.page.place.container == container }.sorted { ($0.page.place.rank, $0.page.id) < ($1.page.place.rank, $1.page.id) }
  }

  public func rows(of database: PageID) -> [PageContent] { pages(in: .database(database)) }

  /// Refuses pages inside one that is gone. What is written in parts stands in the trash meanwhile, which can be emptied between two of them.
  func checkParents(in reads: IndexReads) throws(FolioError) {
    for parent in Set(pages.values.compactMap(\.page.place.container.parent)).sorted() where pages[parent] == nil {
      guard try reads.page(parent) != nil else { throw .absent(parent.ref) }
    }
  }

  /// Every file the bundle names, each once.
  public var files: [FileReference] {
    var seen = Set<BlobID>()
    return pages.values.sorted { $0.page.id < $1.page.id }.flatMap(\.files).filter { seen.insert($0.blob).inserted }
  }
}

extension PageContent {
  public var files: [FileReference] {
    var files = [FileReference]()
    if case .image(let file, _) = page.cover { files.append(file) }
    files += blocks.ordered.compactMap { blocks[$0]?.attributes.file }
    for value in cells.sorted(by: { $0.key < $1.key }).map(\.value) { if case .files(let named) = value { files += named } }
    return files
  }
}

public enum ContentScope: Sendable {
  /// Everything inside the pages too: subpages, rows and what is in them.
  case withDescendants
  case only
}

extension IndexReads {
  /// Loads pages with their blocks, tags, cells and database records. Trashed pages inside them are left out unless asked for.
  public func bundle(of roots: [PageID], scope: ContentScope = .withDescendants, includingTrashed: Bool = false) throws(FolioError) -> ContentBundle {
    var bundle = ContentBundle(roots: [])
    var tagIDs = Set<TagID>()
    var queue = [PageRecord]()
    for id in roots {
      guard let page = try page(id) else { throw .absent(id.ref) }
      bundle.roots.append(id)
      queue.append(page)
    }
    while let page = queue.popLast() {
      guard bundle.pages[page.id] == nil else { continue }
      let blocks = try records(BlockRecord.self, owner: page.id.text)
      var content = PageContent(
        page, blocks: BlockTree(records: blocks, of: page.id), tags: try pageTags(of: page.id).sorted { ($0.addedAt, $0.tag) < ($1.addedAt, $1.tag) }.map(\.tag))
      for block in blocks {
        let rest = BlockRest(text: block.text?.rest ?? StoredRest(), place: block.place.rest)
        if !rest.isEmpty { content.blockRests[block.id] = rest }
      }
      tagIDs.formUnion(content.tags)
      switch page.place.container {
      // A template that makes a database's rows keeps the values they start with as cells of its own page.
      case .database, .template: content.cells = try cells(of: page.id)
      case .workspace, .page: break
      }
      if page.variant == .database { content.database = try databaseContent(of: page.id) }
      for view in content.database?.views ?? [] { tagIDs.formUnion(view.namedTags) }
      bundle.pages[page.id] = content
      guard case .withDescendants = scope else { continue }
      queue += try (pages(in: .page(page.id)) + pages(in: .database(page.id))).filter { includingTrashed || $0.trashedAt == nil }
    }
    for id in tagIDs { bundle.tags[id] = try tag(id) }
    return bundle
  }

  public func databaseContent(of database: PageID) throws(FolioError) -> DatabaseContent {
    let properties = try properties(of: database)
    var options = [OptionRecord]()
    // A property that was a select before still has its choices, which are the words of the cells that name them.
    for property in properties { options += try self.options(of: property.id) }
    return DatabaseContent(properties: properties, options: options, views: try views(of: database))
  }
}
