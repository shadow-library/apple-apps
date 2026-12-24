import Foundation
import ShadowSync

/// What the app's own record says of each page, under the ids the import gives everything, and with the attachments that came along.
struct RecordedPages {
  /// Pages and templates the record names that are no part of the export, but may be in the workspace it is brought into.
  struct Outside: Hashable, Sendable {
    var pages = Set<PageID>()
    var templates = Set<TemplateID>()

    mutating func formUnion(_ other: Outside) {
      pages.formUnion(other.pages)
      templates.formUnion(other.templates)
    }

    func intersection(_ other: Outside) -> Outside { Outside(pages: pages.intersection(other.pages), templates: templates.intersection(other.templates)) }

    /// Those that are still there to be shown.
    static func live(_ wanted: Outside, in reads: IndexReads) throws(FolioError) -> Outside {
      guard wanted != Outside() else { return wanted }
      let ancestry = try PageAncestry(of: wanted.pages, in: reads)
      let templates = Set(try reads.templates().map(\.id))
      return Outside(pages: wanted.pages.filter { ancestry.isLive($0) }, templates: wanted.templates.intersection(templates))
    }
  }

  let ids: BundleIDs
  let outside: Outside
  private let pages: [PageID: PageContent]

  /// `nodes` are the ids of the pages that have files, by the ids of the record.
  init(_ record: ExportRecord, nodes: [PageID: PageID], shelf: AttachmentShelf, files: [String: Int], _ makeID: () -> UUID) {
    var bundle = ContentBundle()
    var outside = Outside()
    for item in record.items where bundle.pages[item.page.id] == nil {
      let database = item.database.map { Self.checked($0, of: item.page.id) }
      let content = PageContent(item.page, blocks: BlockTree(item.page.id, item.blocks ?? []), cells: item.cells, database: database)
      outside.formUnion(content.named)
      bundle.pages[item.page.id] = content
    }
    outside.pages.subtract(bundle.pages.keys)
    var ids = BundleIDs(of: bundle, makeID)
    for (old, new) in nodes { ids.assign(new, to: old) }
    var blobs = [BlobID: BlobID]()
    for (blob, path) in record.places { if let file = files[path].flatMap({ shelf[$0] }) { blobs[blob] = file.blob } }
    self.ids = ids
    self.outside = outside
    pages = bundle.replacing(blobs).renamed(ids).pages
  }

  subscript(item: ExportSidecar.Item) -> PageContent? { pages[ids(item.page.id)] }

  /// Each record once, and only those that belong together.
  private static func checked(_ database: DatabaseContent, of page: PageID) -> DatabaseContent {
    var seen = Set<UUID>()
    let properties = database.properties.filter { $0.database == page && seen.insert($0.id.uuid).inserted }
    let known = Set(properties.map(\.id))
    return DatabaseContent(
      properties: properties.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) },
      options: database.options.filter { known.contains($0.property) && seen.insert($0.id.uuid).inserted }.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) },
      views: database.views.filter { $0.database == page && seen.insert($0.id.uuid).inserted })
  }
}

extension PageContent {
  /// Every page and template the page names.
  fileprivate var named: RecordedPages.Outside {
    var named = RecordedPages.Outside()
    func add(_ text: RichText) {
      for target in text.targets { if let page = target.page { named.pages.insert(page) } }
    }
    for block in blocks.placed.values.map(\.block) {
      add(block.text)
      guard !block.attributes.isEmpty else { continue }
      add(block.attributes.caption)
      for cell in block.attributes.cells.values { add(cell) }
      if let page = block.attributes.page { named.pages.insert(page) }
      if let template = block.attributes.template { named.templates.insert(template) }
    }
    for value in cells.values {
      switch value {
      case .text(let text): add(text)
      case .relation(let pages): named.pages.formUnion(pages)
      default: break
      }
    }
    for property in database?.properties ?? [] { if let related = property.config.relatedDatabase { named.pages.insert(related) } }
    return named
  }
}

extension InlineTarget {
  var page: PageID? {
    switch self {
    case .page(let page), .block(let page, _): page
    case .url, .date: nil
    }
  }
}
