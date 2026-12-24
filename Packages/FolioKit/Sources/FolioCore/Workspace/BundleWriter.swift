import ShadowCore
import ShadowStore

/// Writes a bundle whose ids are not in the store yet, all in one transaction.
public enum BundleWriter {
  /// Puts the roots at the end of a container, in order; what is inside them keeps its place. Tags the workspace has already stay as they are.
  public static func write(_ bundle: ContentBundle, into container: PageContainer, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    let last = try IndexReads(transaction).pages(in: container).last?.place.rank
    guard let ranks = Rank.between(last, nil, count: bundle.roots.count) else { throw FolioError(.invalidRecord, "The container has no room for more pages.") }
    var bundle = bundle
    for (id, rank) in zip(bundle.roots, ranks) { bundle.pages[id]?.page.place = PagePlace(container, rank: rank) }
    try write(bundle, at: moment, in: &transaction)
  }

  /// Writes every page where the bundle has it.
  public static func write(_ bundle: ContentBundle, at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    for tag in bundle.tags.values.sorted(by: { $0.id < $1.id }) { if case .absent = try TagRecord.read(tag.id, in: transaction) { try tag.create(in: &transaction) } }
    for template in bundle.templates { try template.create(in: &transaction) }
    for content in bundle.pages.values.sorted(by: { $0.page.id < $1.page.id }) {
      try content.page.create(in: &transaction)
      try writeBlocks(content.blocks, content.blockRests, at: moment, in: &transaction)
      // A page shows its tags in the order they were added in.
      for (step, tag) in content.tags.enumerated() { try PageTagRecord(page: content.page.id, tag: tag, addedAt: moment.millis + Int64(step)).put(in: &transaction) }
      for (property, value) in content.cells.sorted(by: { $0.key < $1.key }) { try CellRecord(row: content.page.id, property: property, value: value).create(in: &transaction) }
      guard let database = content.database else { continue }
      for property in database.properties { try property.create(in: &transaction) }
      for option in database.options { try option.create(in: &transaction) }
      for view in database.views { try view.create(in: &transaction) }
    }
  }

  private static func writeBlocks(_ tree: BlockTree, _ rests: [BlockID: BlockRest], at moment: EditMoment, in transaction: inout WriteTransaction) throws(FolioError) {
    let version = TextVersion().advanced(by: moment.device)
    for id in tree.ordered {
      guard let entry = tree.placed[id] else { continue }
      let block = entry.block
      let rest = rests[id]
      var place = BlockPlace(page: tree.page, parent: entry.parent, rank: entry.rank)
      var text = block.type.known?.hasText ?? true || !block.text.isEmpty || rest?.text.isEmpty == false ? BlockText(block.text, version: version) : nil
      if let rest {
        place.rest = rest.place
        text?.rest = rest.text
      }
      try BlockRecord(id: id, place: place, type: block.type, text: text, attributes: block.attributes, isChecked: block.isChecked).create(in: &transaction)
    }
  }
}
