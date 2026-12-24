import CryptoKit
import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport

@testable import FolioCore

/// What a workspace holds, for telling two apart.
struct WorkspaceState: Equatable {
  let index: [String: [String]]
  /// Every record as it is stored, removed ones too.
  let records: [String]
}

extension FolioWorkspace {
  func state() async throws -> WorkspaceState {
    try await store.read { transaction in
      let kinds = try EntityArchive.kinds(of: FolioSchema.entities, in: transaction, including: { _, _ in true })
      return WorkspaceState(
        index: try FolioReconcilerTests.contents(in: transaction.database),
        records: kinds.flatMap { kind in kind.entries.map { "\(kind.kind) \(String(decoding: ArchiveRecords.encode($0), as: UTF8.self))" } })
    }
  }

  /// Every stored line, for looking for an id anywhere in it.
  func storedText() async throws -> String { try await state().records.joined(separator: "\n") }

  func bytes(of blob: BlobID) async throws -> Data? { try await localURL(of: blob).map { try Data(contentsOf: $0) } }

  func pages(titled title: String) async throws -> [PageRecord] { try await read { try $0.all(PageRecord.self).filter { $0.title == title } } }
}

/// A workspace with something of every kind in it, and references between them, attachments in every place that can name one.
struct SampleWorkspace {
  let desk: TestDesk
  let bundle: ContentBundle
  let root: PageID
  let template: TemplateID
  let templatePage: PageID
  let trashed: PageID
  let picture: FileReference
  let icon: BlobID
  let versionBody: BlobID
  let conflict: ConflictID

  var blobs: [BlobID] { [picture.blob, icon, versionBody] }

  init(_ desk: TestDesk) async throws {
    let workspace = desk.workspace
    let picture = try await workspace.addFile(Data("a picture".utf8), name: "Picture.png", type: "public.png", size: (width: 4, height: 3))
    let icon = try await workspace.addFile(Data("an icon".utf8), name: "", type: "public.png").blob
    let body = try await workspace.addFile(Data("a long version".utf8), name: "", type: "public.json").blob
    let moment = workspace.moment()
    var bundle = ContentBundleTests.sample(moment)
    let root = bundle.roots[0]
    var attributes = BlockAttributes()
    attributes.file = picture
    bundle.pages[root]?.blocks.insert([BlockBranch(Block(.image, attributes: attributes))], at: BlockPosition(parent: nil, index: 1))
    bundle.pages[root]?.page.icon = .image(icon)
    bundle.pages[root]?.page.cover = .image(picture, offset: 200)
    bundle.pages[root]?.page.favorite = .first
    let (template, templatePage, trashed): (TemplateID, PageID, PageID) = (moment.newID(), moment.newID(), moment.newID())
    let rule = RecurrenceRule(.weekly, start: moment.today)
    bundle.templates = [TemplateRecord(id: template, variant: .page, root: templatePage, name: "Weekly", icon: .image(icon), recurrence: rule, destination: root, rank: .first)]
    bundle.pages[templatePage] = PageContent(
      PageRecord(id: templatePage, createdAt: moment.millis, title: "Weekly", place: PagePlace(.template(template), rank: .first)),
      blocks: BlockTree(templatePage, [BlockBranch(Block(.paragraph, RichText([InlineSpan("Project", InlineStyle(target: .page(root)))])))]))
    let written = bundle
    let conflict: ConflictID = moment.newID()
    let version: VersionID = moment.newID()
    try await workspace.write { moment, transaction in
      try BundleWriter.write(written, at: moment, in: &transaction)
      var trash = PageRecord(id: trashed, createdAt: moment.millis, title: "Trashed", place: PagePlace(.page(root), rank: .first))
      trash.trashedAt = moment.millis
      try trash.create(in: &transaction)
      try VersionRecord(
        id: version, page: root, createdAt: moment.millis, reason: .named, name: "First", title: "Project", digest: sha256Hex("digest"), blockCount: 3, attachments: [picture.blob],
        body: .blob(body)
      ).create(in: &transaction)
      let block = written.pages[root]?.blocks.ordered.first ?? BlockID(UUID.v7())
      try ConflictRecord(id: conflict, page: root, block: block, text: "replaced", keptAt: moment.millis).create(in: &transaction)
      let deleted = TagRecord(id: moment.newID(), name: "deleted")
      try deleted.create(in: &transaction)
      try TagRecord.remove(deleted.id, in: &transaction)
      try SettingsRecord(name: "Notes", trashDays: 90, quickNoteTemplate: template).create(in: &transaction)
    }
    self.desk = desk
    self.bundle = bundle
    self.root = root
    self.template = template
    self.templatePage = templatePage
    self.trashed = trashed
    self.picture = picture
    self.icon = icon
    versionBody = body
    self.conflict = conflict
  }
}

/// Changes a workspace in ways a person would and in some only two devices could, such as moving a page into itself.
enum RandomWorkspace {
  static func grow(_ desk: TestDesk, using generator: inout SeededGenerator, steps: Int) async throws -> [BlobID] {
    var blobs = [BlobID]()
    for index in 0..<4 { blobs.append(try await desk.workspace.addFile(generator.data(count: 10 + index * 700), name: "file \(index)", type: "public.data").blob) }
    let files = blobs
    for _ in 0..<steps {
      let seed = generator.next()
      desk.advance(by: 1)
      let pages = try await desk.workspace.read { reads in try reads.all(PageRecord.self) }
      let trees = try await desk.workspace.read { reads in try pages.prefix(3).map { try reads.blocks(of: $0.id) } }
      let tags = try await desk.workspace.read { reads in try reads.tags() }
      let properties = try await desk.workspace.read { reads in try reads.all(PropertyRecord.self) }
      try await desk.workspace.write { moment, transaction in
        var generator = SeededGenerator(seed: seed)
        try step(&generator, State(pages: pages, trees: trees, tags: tags, properties: properties, files: files), at: moment, in: &transaction)
      }
    }
    return blobs
  }

  private struct State {
    let pages: [PageRecord]
    let trees: [BlockTree]
    let tags: [TagRecord]
    let properties: [PropertyRecord]
    let files: [BlobID]
  }

  private static func step(_ generator: inout SeededGenerator, _ state: State, at moment: EditMoment, in transaction: inout WriteTransaction) throws {
    let page = state.pages.randomElement(using: &generator)
    let file = FileReference(blob: generator.pick(from: state.files), name: generator.unicodeString(maxLength: 8), type: "public.data", bytes: 1)
    switch generator.int(in: 0...11) {
    case 0, 1, 2:
      let id: PageID = moment.newID()
      let isDatabase = generator.chance(0.2)
      let container: PageContainer = page.map { $0.variant == .database ? .database($0.id) : .page($0.id) } ?? .workspace
      var record = PageRecord(
        id: id, variant: isDatabase ? .database : .page, createdAt: moment.millis, title: generator.unicodeString(maxLength: 20),
        place: PagePlace(generator.chance(0.5) ? container : .workspace, rank: .first))
      if generator.chance(0.3) { record.cover = .image(file, offset: 10) }
      var database: DatabaseContent?
      if isDatabase {
        let property = PropertyRecord(id: moment.newID(), database: id, name: "Files", type: .files, rank: .first)
        database = DatabaseContent(properties: [property], views: [ViewRecord(id: moment.newID(), database: id, name: "All", layout: .table, rank: .first)])
      }
      try BundleWriter.write(ContentBundle(roots: [id], pages: [id: PageContent(record, database: database)]), at: moment, in: &transaction)
    case 3, 4, 5:
      guard let tree = state.trees.randomElement(using: &generator) else { return }
      var edited = tree
      for _ in 0..<4 { BlockTreeTests.randomEdit(&edited, using: &generator) }
      if let id = edited.ordered.randomElement(using: &generator) { edited.update(id) { $0.attributes.file = file } }
      _ = try BlockWrites.commit(edited, from: tree, at: moment, in: &transaction)
    case 6:
      guard let page else { return }
      let tag = state.tags.randomElement(using: &generator) ?? TagRecord(id: moment.newID(), name: generator.asciiString(maxLength: 6))
      if case .absent = try TagRecord.read(tag.id, in: transaction) { try tag.create(in: &transaction) }
      try PageTagRecord(page: page.id, tag: tag.id, addedAt: moment.millis).put(in: &transaction)
    case 7:
      guard let page, let other = state.pages.randomElement(using: &generator) else { return }
      try PageRecord.edit(page.id, in: &transaction) { $0.place = PagePlace(.page(other.id), rank: .first) }
    case 8:
      guard let page else { return }
      try PageRecord.edit(page.id, in: &transaction) { $0.trashedAt = $0.trashedAt == nil ? moment.millis : nil }
    case 9:
      guard let property = state.properties.randomElement(using: &generator) else { return }
      guard let row = state.pages.first(where: { $0.place.container == .database(property.database) }) else { return }
      try CellRecord(row: row.id, property: property.id, value: .files([file])).save(in: &transaction)
    case 10:
      if let tag = state.tags.randomElement(using: &generator) { try TagRecord.remove(tag.id, in: &transaction) }
    default:
      guard let page else { return }
      try VersionRecord(
        id: moment.newID(), page: page.id, createdAt: moment.millis, reason: .automatic, title: page.title, digest: sha256Hex(page.title), blockCount: 0, attachments: [file.blob],
        body: .inline(["blocks": []])
      ).create(in: &transaction)
    }
  }
}
