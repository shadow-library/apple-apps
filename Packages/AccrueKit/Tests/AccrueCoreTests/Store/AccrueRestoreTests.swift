import Foundation
import ShadowCore
import ShadowStore
import ShadowSync
import ShadowTestSupport
import Testing

@testable import AccrueCore

@Suite("AccrueRestore", TestTimeLimit.standard)
struct AccrueRestoreTests {
  private static let zone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
  private static let now = Date(timeIntervalSince1970: 1_795_000_000)
  private static let image = Data((0..<4096).map { UInt8($0 % 251) })

  @Test("should restore every record, change and receipt image exactly, and read the same money")
  func shouldRestoreExactly() async throws {
    let world = try RestoreWorld()
    defer { world.remove() }
    let source = try world.open("Source")
    let blob = try await Self.fill(source)
    let target = try world.open("Target")

    try await AccrueRestore.restore(try await Self.contents(of: source, imagesIn: world.root), into: target)

    #expect(try await Self.entities(of: target) == Self.entities(of: source))
    let restored = try #require(try await VaultBlobs(store: target).localURL(of: blob))
    #expect(try Data(contentsOf: restored) == Self.image)
    #expect(try await VaultBlobs(store: target).status(of: blob) == .waitingToUpload)
    #expect(try await !target.pendingChanges(limit: 1).isEmpty, "the restored data waits for upload")

    let today = try DayClock(timeZone: Self.zone).localDate(at: Int64(Self.now.timeIntervalSince1970 * 1000))
    #expect(try await MoneyReads.budgetStandings(in: target, today: today) == MoneyReads.budgetStandings(in: source, today: today))
    #expect(try await SavingsReads.overview(in: target, today: today) == SavingsReads.overview(in: source, today: today))
    let expenses = try await source.read { transaction in try MoneyBook.load(from: transaction) }.expenses
    let refunded = try #require(expenses.first { $0.merchant == "Market Hall" && $0.amountMinor == 3_585 })
    #expect(try await MoneyReads.history(of: refunded.id, in: target).entries == MoneyReads.history(of: refunded.id, in: source).entries)
  }

  @Test("should refuse a vault that holds data and change nothing")
  func shouldRefuseAVaultWithData() async throws {
    let world = try RestoreWorld()
    defer { world.remove() }
    let source = try world.open("Source")
    _ = try await Self.fill(source)
    let target = try world.open("Target")
    #expect(try await AccrueRestore.isEmpty(target))
    try await MoneyReadsFixture.seed(target, [MoneyReadsFixture.expense(1, 500, "EUR", on: "2026-11-20")])
    let before = try await Self.entities(of: target)

    let contents = try await Self.contents(of: source, imagesIn: world.root)
    let error = await #expect(throws: AccrueRestoreError.self) { try await AccrueRestore.restore(contents, into: target) }
    guard case .vaultNotEmpty? = error else { throw RestoreTestFailure("expected vaultNotEmpty, got \(String(describing: error))") }

    #expect(try await Self.entities(of: target) == before)
    #expect(try await !AccrueRestore.isEmpty(target))
    #expect(try Self.blobFiles(target).isEmpty)
  }

  @Test("should refuse a newer registry, a foreign or repeated entity and a receipt image no record names, before writing anything")
  func shouldRefuseBeforeWriting() async throws {
    let world = try RestoreWorld()
    defer { world.remove() }
    let source = try world.open("Source")
    let blob = try await Self.fill(source)
    let contents = try await Self.contents(of: source, imagesIn: world.root)
    let stray = try #require(BlobID(String(repeating: "ef", count: 32)))
    let first = try #require(contents.entities.first)
    let foreign = ImportedEntity.record(EntityRef(kind: try #require(SyncKernelSchema.entities.first).kind, key: first.ref.key), fields: [:])
    let malformed = ImportedEntity.record(MoneyReadsFixture.expense(1, 1, "EUR", on: "2026-11-20").ref, fields: ["colour": "red"])
    let file = contents.receiptImages[0].file
    let short = try Self.file(Data([1, 2]), in: world.root)
    let link = world.root.appending(path: "link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

    func replacing(version: Int = AccrueSchema.version, adding: [ImportedEntity] = [], images: [AccrueRestoreContents.ReceiptImage]? = nil) -> AccrueRestoreContents {
      AccrueRestoreContents(registryVersion: version, entities: contents.entities + adding, receiptImages: images ?? contents.receiptImages)
    }
    let cases: [(String, AccrueRestoreContents, String)] = [
      ("newer registry", replacing(version: AccrueSchema.version + 1), "accrue_restore.registry_too_new"),
      ("registry zero", replacing(version: 0), "accrue_restore.registry_unknown"),
      ("sync bookkeeping", replacing(adding: [foreign]), "accrue_restore.refused"),
      ("entity listed twice", replacing(adding: [first]), "accrue_restore.refused"),
      ("unknown field", replacing(adding: [malformed]), "accrue_restore.refused"),
      ("unnamed image", replacing(images: [.init(blob: stray, file: file)]), "accrue_restore.receipt"),
      ("image listed twice", replacing(images: contents.receiptImages + contents.receiptImages), "accrue_restore.receipt"),
      ("image of another size", replacing(images: [.init(blob: blob, file: short)]), "accrue_restore.receipt"),
      ("symbolic link", replacing(images: [.init(blob: blob, file: link)]), "accrue_restore.receipt"),
      ("missing file", replacing(images: [.init(blob: blob, file: world.root.appending(path: "nowhere"))]), "accrue_restore.receipt"),
    ]
    let target = try world.open("Target")
    for (name, refused, code) in cases {
      let error = await #expect(throws: AccrueRestoreError.self, "\(name) is refused") { try await AccrueRestore.restore(refused, into: target) }
      #expect(error?.code == code, "\(name) is refused for its reason, not \(String(describing: error))")
      #expect(try await AccrueRestore.isEmpty(target), "\(name) wrote nothing")
    }
    #expect(try Self.blobFiles(target).isEmpty)
  }

  @Test("should leave the vault empty and keep no receipt image when the import fails, and restore on the next try")
  func shouldRollBackWhenTheImportFails() async throws {
    let world = try RestoreWorld()
    defer { world.remove() }
    let source = try world.open("Source")
    let blob = try await Self.fill(source)
    let contents = try await Self.contents(of: source, imagesIn: world.root)
    let entities = contents.entities.map { entity -> ImportedEntity in
      guard case .record(let ref, var fields) = entity, ref.kind == AccrueKind.subscription.entityKind else { return entity }
      fields[SubscriptionField.note.rawValue] = .string(String(repeating: "9", count: VaultStore.maximumChangeBytes))
      return .record(ref, fields: fields)
    }
    let oversized = AccrueRestoreContents(registryVersion: contents.registryVersion, entities: entities, receiptImages: contents.receiptImages)
    try AccrueRestore.check(oversized)
    let target = try world.open("Target")

    let error = await #expect(throws: AccrueRestoreError.self) { try await AccrueRestore.restore(oversized, into: target) }
    guard case .store(.changeTooLarge)? = error else { throw RestoreTestFailure("expected the import to fail, got \(String(describing: error))") }
    #expect(try await AccrueRestore.isEmpty(target))
    #expect(try await target.pendingChanges(limit: 1).isEmpty)
    #expect(try Self.blobFiles(target).isEmpty, "the staged receipt image is removed")

    try await AccrueRestore.restore(contents, into: target)
    #expect(try await VaultBlobs(store: target).localURL(of: blob) != nil)
  }

  private static func fill(_ store: VaultStore) async throws -> BlobID {
    try await AccrueDemo.seed(store, now: now, zone: zone, currency: MoneyReadsFixture.currency("EUR"))
    let blob = try await VaultBlobs(store: store).put(image)
    let receipt = ReceiptRecord(id: UUID(), blob: try #require(BlobName(blob.description)), contentType: "image/jpeg", byteCount: image.count)
    try await store.write { transaction in _ = try receipt.create(in: &transaction) }
    return blob
  }

  private static func contents(of store: VaultStore, imagesIn root: URL) async throws -> AccrueRestoreContents {
    var images = [AccrueRestoreContents.ReceiptImage]()
    let receipts = try await store.read { transaction in try ReceiptRecord.listing(in: transaction) }
    for receipt in receipts.entries.map(\.record) {
      let blob = try #require(BlobID(receipt.blob.name))
      let held = try #require(try await VaultBlobs(store: store).localURL(of: blob))
      images.append(.init(blob: blob, file: try file(try Data(contentsOf: held), in: root)))
    }
    return AccrueRestoreContents(registryVersion: AccrueSchema.version, entities: try await entities(of: store), receiptImages: images)
  }

  /// Every entity of the data kinds as stored, appended items in the order of their clocks, which is what an export keeps.
  private static func entities(of store: VaultStore) async throws -> [ImportedEntity] {
    let kinds = AccrueRestore.dataKinds.sorted()
    return try await store.read { transaction in
      try kinds.flatMap { kind in
        try transaction.states(ofKind: kind).sorted { first, second in
          guard case .appended(let one) = first.state, case .appended(let other) = second.state, one.clock != other.clock else { return first.ref < second.ref }
          return one.clock < other.clock
        }
        .compactMap { ref, state -> ImportedEntity? in
          switch state {
          case .purged: nil
          case .record(let record): .record(ref, fields: record.fields.reduce(into: [:]) { $0[$1.key.value] = $1.value.value })
          case .appended(let appended): .appended(ref, item: appended.item)
          case .revisioned: throw RestoreTestFailure("\(ref.kind) is revisioned, which no Shadow Accrue kind is")
          }
        }
      }
    }
  }

  private static func file(_ data: Data, in root: URL) throws -> URL {
    let url = root.appending(path: "image-\(UUID().uuidString)")
    try data.write(to: url)
    return url
  }

  private static func blobFiles(_ store: VaultStore) throws -> [String] {
    guard let directory = store.blobDirectory, FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
  }
}

private struct RestoreWorld {
  let root: URL

  init() throws {
    root = try AccrueStoreFixture.temporaryDirectory()
  }

  func open(_ name: String) throws -> VaultStore {
    let now = Date(timeIntervalSince1970: 1_795_000_000)
    return try AccrueStore.open(try AccrueVault(directory: root.appending(path: "Vaults", directoryHint: .isDirectory), name: name), wallClock: { now })
  }

  func remove() {
    try? FileManager.default.removeItem(at: root)
  }
}

private struct RestoreTestFailure: Error, CustomStringConvertible {
  let description: String

  init(_ description: String) {
    self.description = description
  }
}
