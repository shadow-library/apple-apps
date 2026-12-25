import Foundation
import ShadowCore
import ShadowStore

/// A record that is made anew under other ids when its page is (`PageRecovery`).
protocol RecoverableRecord: IndexedRecord {
  /// The records it belongs to, whose ids it has to follow.
  var holders: [EntityRef] { get }

  func renamed(_ ids: BundleIDs) -> Self
}

extension FolioKind {
  /// Nil for what does not belong to a page.
  var recoverable: (any RecoverableRecord.Type)? {
    switch self {
    case .page: PageRecord.self
    case .template: TemplateRecord.self
    case .block: BlockRecord.self
    case .cell: CellRecord.self
    case .pageTag: PageTagRecord.self
    case .property: PropertyRecord.self
    case .option: OptionRecord.self
    case .view: ViewRecord.self
    case .conflict: ConflictRecord.self
    case .version: VersionRecord.self
    case .tag, .settings: nil
    }
  }
}

extension PageRecord: RecoverableRecord {
  var holders: [EntityRef] { place.container.holder.map { [$0] } ?? [] }
}

extension TemplateRecord: RecoverableRecord {
  var holders: [EntityRef] { [root, database, destination].compactMap { $0?.ref } }
}

extension PropertyRecord: RecoverableRecord {
  var holders: [EntityRef] { [database.ref] }
}

extension OptionRecord: RecoverableRecord {
  var holders: [EntityRef] { [property.ref] }
}

extension ViewRecord: RecoverableRecord {
  var holders: [EntityRef] { [database.ref] }
}

extension CellRecord: RecoverableRecord {
  var holders: [EntityRef] { [row.ref, property.ref] + (value?.choices ?? []) }

  func renamed(_ ids: BundleIDs) -> CellRecord { CellRecord(row: ids(row), property: ids(property), value: value?.renamed(ids)) }
}

extension CellValue {
  /// The options it names.
  var choices: [EntityRef] {
    switch self {
    case .option(let id): [id.ref]
    case .options(let ids): ids.map(\.ref)
    default: []
    }
  }
}

extension PageTagRecord: RecoverableRecord {
  var holders: [EntityRef] { [page.ref] }

  func renamed(_ ids: BundleIDs) -> PageTagRecord { PageTagRecord(page: ids(page), tag: tag, addedAt: addedAt) }
}

extension ConflictRecord: RecoverableRecord {
  var holders: [EntityRef] { [page.ref, block.ref] }

  func renamed(_ ids: BundleIDs) -> ConflictRecord {
    ConflictRecord(id: ids(id), page: ids(page), block: ids(block), place: place, text: text.renamed(ids), keptAt: keptAt)
  }
}

extension VersionRecord: RecoverableRecord {
  var holders: [EntityRef] { [page.ref] }

  /// What it holds stays as it was written, and takes the new ids where it is read.
  func renamed(_ ids: BundleIDs) -> VersionRecord {
    var copy = self
    copy.id = ids(id)
    copy.page = ids(page)
    return copy
  }
}

extension BlockRecord: RecoverableRecord {
  var holders: [EntityRef] { [place.page.ref] + (place.parent.map { [$0.ref] } ?? []) }

  /// With the versions of its texts, so that where two devices make the same block anew with different texts, neither is lost.
  func renamed(_ ids: BundleIDs) -> BlockRecord {
    var copy = BlockRecord(
      id: ids(id), place: ids(place) { $0.move(to: ids($0.page), parent: $0.parent.map { ids($0) }, rank: $0.rank) }, type: type,
      text: text.map { text in ids(text) { $0.text = $0.text.renamed(ids) } }, attributes: attributes.renamed(ids), isChecked: isChecked)
    copy.attributeVersions = attributeVersions
    return copy
  }
}

extension PageContainer {
  var holder: EntityRef? {
    switch self {
    case .workspace: nil
    case .page(let id), .database(let id): id.ref
    case .template(let id): id.ref
    }
  }
}
