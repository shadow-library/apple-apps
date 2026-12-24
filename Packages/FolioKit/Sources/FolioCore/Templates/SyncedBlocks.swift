import Foundation
import ShadowCore
import ShadowStore

/// Synced blocks: one reusable block shown in many places.
public struct SyncedBlocks: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Puts a synced block into a page after a block or at its end.
  @discardableResult
  public func insert(_ template: TemplateID, into page: PageID, after block: BlockID? = nil) async throws(FolioError) -> BlockID {
    try await workspace.write { moment, transaction in
      let synced = try Self.block(template, for: page, at: moment, IndexReads(transaction))
      _ = try PageBlocks.insert([BlockBranch(synced)], into: page, after: block, at: moment, in: &transaction)
      return synced.id
    }
  }

  /// A synced block for an editor to put into the page itself; nothing is written.
  public func block(_ template: TemplateID, for page: PageID) async throws(FolioError) -> Block {
    let moment = workspace.moment()
    return try await workspace.read { reads in try Self.block(template, for: page, at: moment, reads) }
  }

  /// Turns a synced block into a copy of what it shows, in its place, and returns the blocks put there. A copy has the same ids whichever device makes it.
  @discardableResult
  public func unlink(_ block: BlockID, on page: PageID) async throws(FolioError) -> [BlockID] {
    try await workspace.write { moment, transaction in
      let reads = IndexReads(transaction)
      _ = try PageBlocks.editable(page, reads)
      guard let template = try BlockRecord.read(block, in: transaction).live.flatMap(\.syncedTemplate) else { throw FolioError.absent(block.ref) }
      guard let record = try DeletedTemplates.recordOrLive(template, reads) else { throw FolioError.absent(template.ref) }
      return try Self.unlink([block], on: page, with: TemplateContent.load(record, in: reads), at: moment, in: &transaction)
    }
  }

  private static func block(_ template: TemplateID, for page: PageID, at moment: EditMoment, _ reads: IndexReads) throws(FolioError) -> Block {
    guard let record = try reads.template(template) else { throw .absent(template.ref) }
    guard record.variant == .block else { throw .templateWrongVariant(record, for: "a synced block") }
    _ = try PageBlocks.editable(page, reads)
    try SyncedContent.check([template], on: page, reads)
    var attributes = BlockAttributes()
    attributes.template = template
    return Block(id: moment.newID(), .synced, attributes: attributes)
  }

  static func unlink(
    _ blocks: [BlockID], on page: PageID, with content: TemplateContent, at moment: EditMoment, in transaction: inout WriteTransaction
  ) throws(FolioError) -> [BlockID] {
    let base = try IndexReads(transaction).blocks(of: page)
    var edited = base
    var inserted = [BlockID]()
    for block in blocks {
      guard let position = edited.position(of: block) else { continue }
      var copy = TemplateEngine.copy(content.bundle, at: moment.millis) { $0 == content.template.root.uuid ? page.uuid : TemplateIDs.unlinked($0, from: block) }
      guard let made = copy.pages.removeValue(forKey: page) else { continue }
      // What shows the reusable block again inside itself would only be the same synced block once more.
      let branches = made.blocks.branches.compactMap { $0.without { $0.syncedTemplate == content.template.id } }
      edited.remove(block)
      inserted += edited.insert(branches, at: position)
      try writeOnce(copy, into: page, at: moment, in: &transaction)
    }
    try BlockWrites.commit(edited, from: base, at: moment.shared(), in: &transaction)
    return inserted
  }

  /// Leaves the pages alone when an earlier copy, undone since, or one from another device wrote them.
  private static func writeOnce(_ bundle: ContentBundle, into page: PageID, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    for id in bundle.pages.keys { guard case .absent = try PageRecord.read(id, in: transaction) else { return } }
    try PageBlocks.writeSubpages(of: bundle, into: page, at: moment.shared(), in: &transaction)
  }
}

extension BlockRecord {
  fileprivate var syncedTemplate: TemplateID? { type == .synced ? attributes.template : nil }
}

extension BlockBranch {
  /// The branch without the blocks that match and what is inside them.
  func without(_ matches: (Block) -> Bool) -> BlockBranch? { matches(block) ? nil : BlockBranch(block, children.compactMap { $0.without(matches) }) }
}

/// Ids that several devices work out alike for what each of them makes on its own. The names and domains are frozen.
enum TemplateIDs {
  static func page(of template: TemplateID, on day: CivilDate) -> PageID { PageID(derivedID("\(FolioCore.identifier).recurring-page", "\(template)|\(day)")) }

  static func copy(of id: UUID, of template: TemplateID, on day: CivilDate) -> UUID {
    derivedID("\(FolioCore.identifier).recurring-copy", "\(template)|\(day)|\(id.lowercasedString)")
  }

  static func unlinked(_ id: UUID, from block: BlockID) -> UUID { derivedID("\(FolioCore.identifier).unlinked-block", "\(block)|\(id.lowercasedString)") }
}
