import Foundation
import GRDB
import ShadowCore
import ShadowStore

/// What the synced blocks of a page show: the blocks of reusable blocks, and those of the synced blocks inside them, read at once.
public struct SyncedContent: Sendable, Equatable {
  public struct Source: Sendable, Equatable {
    public let template: TemplateID
    public let name: String
    public let icon: PageIcon?
    /// The page that holds the blocks: editing it changes every place that shows them.
    public let page: PageID
    public let blocks: BlockTree
    /// The reusable block was deleted. Its blocks are still shown, and once it goes for good each place gets a copy of its own.
    public let isDeleted: Bool
  }

  public enum State: Sendable, Equatable {
    case shown(Source)
    /// It would show itself, which two devices can bring about together. Show a note in its place.
    case loop
    /// The reusable block is gone, or has not arrived from the other device yet.
    case gone
  }

  private let sources: [TemplateID: Source]
  /// The template the page itself belongs to.
  private let owner: TemplateID?

  /// Observe `block` and `template`.
  public static func load(on page: PageID, in reads: IndexReads) throws(FolioError) -> SyncedContent {
    var sources = [TemplateID: Source]()
    var queue = try templates(on: page, reads)
    while let id = queue.popFirst() {
      guard sources[id] == nil, let source = try source(id, reads) else { continue }
      sources[id] = source
      queue.formUnion(source.blocks.placed.values.compactMap(\.block.syncedTemplate))
    }
    let owner: TemplateID? = if case .template(let id) = try reads.page(page)?.place.container { id } else { nil }
    return SyncedContent(sources: sources, owner: owner)
  }

  /// What a synced block of `template` shows; `path` names the templates whose synced blocks it is inside, outermost first.
  public func state(of template: TemplateID?, inside path: [TemplateID] = []) -> State {
    guard let template else { return .gone }
    if template == owner || path.contains(template) { return .loop }
    return sources[template].map { .shown($0) } ?? .gone
  }

  static func templates(on page: PageID, _ reads: IndexReads) throws(FolioError) -> Set<TemplateID> {
    Set(try reads.fetch(BlockRecord.self, "WHERE owner = ? AND json_extract(members, '$.type') = ?", [page.text, BlockType.synced.rawValue]).compactMap(\.attributes.template))
  }

  private static func source(_ id: TemplateID, _ reads: IndexReads) throws(FolioError) -> Source? {
    guard let template = try DeletedTemplates.recordOrLive(id, reads), try reads.page(template.root) != nil else { return nil }
    return Source(
      template: id, name: template.name, icon: template.icon, page: template.root, blocks: try reads.blocks(of: template.root), isDeleted: try reads.template(id) == nil)
  }

  /// Refuses blocks that would show the page they are put into.
  static func check(_ blocks: BlockTree, on page: PageID, _ reads: IndexReads) throws(FolioError) {
    try check(Set(blocks.placed.values.compactMap(\.block.syncedTemplate)), on: page, reads)
  }

  static func check(_ templates: Set<TemplateID>, on page: PageID, _ reads: IndexReads) throws(FolioError) {
    guard case .template(let owner) = try reads.page(page)?.place.container else { return }
    for template in templates {
      var seen: Set<TemplateID> = [template]
      var queue = [template]
      while let next = queue.popLast() {
        guard next != owner else { throw .templateSyncedLoop(template, on: page) }
        guard let root = try DeletedTemplates.recordOrLive(next, reads)?.root else { continue }
        for inner in try Self.templates(on: root, reads) where seen.insert(inner).inserted { queue.append(inner) }
      }
    }
  }
}

extension Block {
  /// The reusable block a synced block shows.
  var syncedTemplate: TemplateID? { type == .synced ? attributes.template : nil }
}
