import Foundation
import ShadowSync

/// What an import is going to make, read from the files and not yet written. Nothing of it is in the workspace until `Importer.apply`, and what it unpacked is thrown
/// away with it.
public struct ImportPlan: Sendable {
  public enum Origin: Hashable, Sendable {
    /// A Notion export, in Markdown and CSV or in HTML.
    case notion
    /// An export of this app, with its own record of what the files cannot say.
    case folio
    /// Any other files.
    case files
  }

  public struct Counts: Hashable, Sendable {
    /// Pages that are neither folders, databases nor rows.
    public var pages = 0
    public var folders = 0
    public var databases = 0
    public var rows = 0
    public var attachments = 0
    public var attachmentBytes = 0
  }

  /// A page as the preview lists it.
  public struct Entry: Hashable, Sendable, Identifiable {
    /// Tells the entries apart. The pages that are made of them get ids of their own.
    public let id: PageID
    /// Empty for a page without a title.
    public let title: String
    public let icon: PageIcon?
    public let variant: PageVariant
    /// Of a database, whose rows are not listed.
    public let rows: Int
    public let children: [Entry]
  }

  public let origin: Origin
  public let counts: Counts
  /// The outermost pages in order, with what is in them.
  public let outline: [Entry]
  /// What does not come along as it is, or at all.
  public let warnings: [ImportWarning]
  /// What the files are called together, for the folder they go into: the name of the archive or of the folder; nil for single files.
  public let suggestedTitle: String?

  /// Whether there is nothing to import. The warnings say why.
  public var isEmpty: Bool { bundle.isEmpty }

  let bundle: ContentBundle
  /// Where the content of each attachment is, by the id that stands in for it.
  let attachments: [BlobID: AttachmentShelf.Item]
  let archives: [URL]
  /// Kept for as long as the plan is, since some of its files are in there.
  let scratch: ImportScratch

  init(_ bundle: ContentBundle, _ origin: Origin, attachments: [BlobID: AttachmentShelf.Item], archives: [URL], scratch: ImportScratch, warnings: [ImportWarning], title: String?) {
    self.origin = origin
    self.bundle = bundle
    self.archives = archives
    self.scratch = scratch
    self.warnings = warnings
    let named = bundle.mentions.declared
    self.attachments = attachments.filter { named[$0.key] != nil }
    let tree = PageTree(bundle)
    outline = bundle.roots.compactMap { tree.entry(for: $0) }
    suggestedTitle = title.flatMap { $0.isEmpty ? nil : $0 }
    var counts = Counts()
    for content in bundle.pages.values {
      switch content.page.variant.known {
      case .folder: counts.folders += 1
      case .database: counts.databases += 1
      case .page, nil: if content.page.place.container.isDatabase { counts.rows += 1 } else { counts.pages += 1 }
      }
    }
    counts.attachments = self.attachments.count
    counts.attachmentBytes = self.attachments.values.reduce(0) { $0 + $1.file.bytes }
    self.counts = counts
  }
}

/// Which page is in which, looked up once for a whole bundle.
struct PageTree {
  private let bundle: ContentBundle
  private let children: [PageID: [PageID]]

  init(_ bundle: ContentBundle) {
    self.bundle = bundle
    let inside = bundle.pages.values.filter { $0.page.place.container.parent != nil }.sorted { ($0.page.place.rank, $0.page.id) < ($1.page.place.rank, $1.page.id) }
    children = Dictionary(grouping: inside.map(\.page)) { $0.place.container.parent ?? $0.id }.mapValues { $0.map(\.id) }
  }

  func children(of page: PageID) -> [PageID] { children[page] ?? [] }

  /// Every page after the one it is in.
  var ordered: [PageID] { ordered(from: bundle.roots) }

  private func ordered(from pages: [PageID]) -> [PageID] {
    var result = [PageID]()
    var stack = Array(pages.reversed())
    while let next = stack.popLast() {
      result.append(next)
      stack += children(of: next).reversed()
    }
    return result
  }

  func entry(for id: PageID) -> ImportPlan.Entry? {
    var entries = [PageID: ImportPlan.Entry]()
    // Each after those in it, so that no page asks for its own.
    for id in ordered(from: [id]).reversed() {
      guard let page = bundle.pages[id]?.page else { continue }
      let isDatabase = page.variant == .database
      // Pages inside rows are found through the database.
      let inside = children(of: id)
      entries[id] = ImportPlan.Entry(
        id: id, title: page.title, icon: page.icon, variant: page.variant.known ?? .page, rows: isDatabase ? inside.count : 0,
        children: (isDatabase ? inside.flatMap(children(of:)) : inside).compactMap { entries[$0] })
    }
    return entries[id]
  }
}

extension ContentBundle {
  /// A folder is only ever at the top or in another. One inside anything else becomes a page that leads to what is in it.
  func settlingFolders(allowed: Bool, _ moment: EditMoment) -> ContentBundle {
    guard pages.values.contains(where: { $0.page.variant == .folder }) else { return self }
    var bundle = self
    let tree = PageTree(self)
    var folders = Set<PageID>()
    for id in tree.ordered {
      guard let content = bundle.pages[id], content.page.variant == .folder else { continue }
      let parent = content.page.place.container.parent.flatMap { bundle.pages[$0] == nil ? nil : $0 }
      if parent.map(folders.contains) ?? allowed {
        folders.insert(id)
        continue
      }
      let links = tree.children(of: id).compactMap { bundle.pages[$0]?.page }.map { page in
        BlockBranch(PageLinks.block(showing: page.id, variant: page.variant, view: bundle.pages[page.id]?.database?.views.first?.id, id: moment.newID()))
      }
      bundle.pages[id]?.page = content.page.asPage
      bundle.pages[id]?.blocks = BlockTree(id, content.blocks.branches + links)
    }
    return bundle
  }
}

extension PageRecord {
  fileprivate var asPage: PageRecord {
    var page = self
    page.variant = .known(.page)
    return page
  }
}
