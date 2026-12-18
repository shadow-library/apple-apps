import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

public enum AccrueRestoreError: DomainFailure {
  case vaultNotEmpty
  case registryTooNew(found: Int, supported: Int)
  case registryUnknown(found: Int)
  case refused(String)
  case receipt(String)
  case blob(BlobError)
  case store(StoreError)

  public var code: String {
    switch self {
    case .vaultNotEmpty: "accrue_restore.vault_not_empty"
    case .registryTooNew: "accrue_restore.registry_too_new"
    case .registryUnknown: "accrue_restore.registry_unknown"
    case .refused: "accrue_restore.refused"
    case .receipt: "accrue_restore.receipt"
    case .blob(let error): error.code
    case .store(let error): error.code
    }
  }

  public var errorDescription: String? {
    switch self {
    case .vaultNotEmpty: "The vault already holds data, so nothing was restored."
    case .registryTooNew(let found, let supported): "The vault was exported at registry version \(found); this build reads up to version \(supported)."
    case .registryUnknown(let found): "The export names registry version \(found), which no build wrote."
    case .refused(let reason), .receipt(let reason): reason
    case .blob(let error): error.errorDescription
    case .store(let error): error.errorDescription
    }
  }

  public var storeFailure: StoreError? {
    guard case .store(let error) = self else { return nil }
    return error
  }
}

public struct AccrueRestoreContents: Sendable {
  public struct ReceiptImage: Sendable {
    public let blob: BlobID
    public let file: URL

    public init(blob: BlobID, file: URL) {
      self.blob = blob
      self.file = file
    }
  }

  public let registryVersion: Int
  /// Written in this order and stamped with this store's clocks, so an appended kind's items must come in the order of the clocks they were exported with:
  /// refunds are read from the expense changes in clock order.
  public let entities: [ImportedEntity]
  public let receiptImages: [ReceiptImage]

  public init(registryVersion: Int, entities: [ImportedEntity], receiptImages: [ReceiptImage]) {
    self.registryVersion = registryVersion
    self.entities = entities
    self.receiptImages = receiptImages
  }
}

/// Puts an export back into an empty vault, and only there: never a merge. The entities and the receipt images' rows commit in one transaction.
public enum AccrueRestore {
  /// Every kind the registry declares except sync's bookkeeping, which is never exported.
  public static let dataKinds = Set(AccrueSchema.registry.schemas.map(\.kind)).subtracting(SyncKernelSchema.entities.map(\.kind))

  public static func isEmpty(_ store: VaultStore) async throws(StoreError) -> Bool {
    try await store.read { transaction in try !transaction.holdsEntities(ofKinds: dataKinds) }
  }

  public static func check(_ contents: AccrueRestoreContents) throws(AccrueRestoreError) {
    guard contents.registryVersion >= 1 else { throw .registryUnknown(found: contents.registryVersion) }
    guard contents.registryVersion <= AccrueSchema.version else { throw .registryTooNew(found: contents.registryVersion, supported: AccrueSchema.version) }
    var refs = Set<EntityRef>()
    for entity in contents.entities {
      let ref = entity.ref
      guard dataKinds.contains(ref.kind) else { throw .refused("kind \(ref.kind) does not belong in a Shadow Accrue export") }
      guard refs.insert(ref).inserted else { throw .refused("\(ref.kind)/\(ref.key) is listed twice") }
      if let refusal = AccrueSchema.registry.importRefusal(of: entity) { throw .refused(refusal) }
    }
    try checkReceipts(contents)
  }

  public static func restore(_ contents: AccrueRestoreContents, into store: VaultStore) async throws(AccrueRestoreError) {
    try check(contents)
    guard try await emptiness(of: store) else { throw .vaultNotEmpty }
    let staged = try await stage(contents.receiptImages, in: store)
    let entry = StoreImport(
      store: store, entities: contents.entities, kinds: dataKinds,
      alongside: { database in for blob in staged.blobs { try blob.record(in: database) } })
    do {
      _ = try await VaultStore.importEntities([entry])
    } catch {
      staged.discard()
      throw .store(error)
    }
  }

  private static func emptiness(of store: VaultStore) async throws(AccrueRestoreError) -> Bool {
    do {
      return try await isEmpty(store)
    } catch {
      throw .store(error)
    }
  }

  private static func checkReceipts(_ contents: AccrueRestoreContents) throws(AccrueRestoreError) {
    var receipts = [String: Int64]()
    for case .record(let ref, let fields) in contents.entities where ref.kind == AccrueKind.receipt.entityKind {
      guard let blob = fields[ReceiptField.blob.rawValue]?.stringValue else { continue }
      receipts[blob] = fields[ReceiptField.byteCount.rawValue]?.intValue ?? -1
    }
    var named = Set<BlobID>()
    for image in contents.receiptImages {
      guard named.insert(image.blob).inserted else { throw .receipt("receipt image \(image.blob) is listed twice") }
      guard let byteCount = receipts[image.blob.description] else { throw .receipt("no receipt names image \(image.blob)") }
      let values = try? image.file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
      guard let values, values.isRegularFile == true, values.isSymbolicLink != true else { throw .receipt("receipt image \(image.blob) is not a file") }
      guard values.fileSize.map(Int64.init) == byteCount else { throw .receipt("receipt image \(image.blob) is not the size its receipt records") }
    }
  }

  private struct StagedBlobs: Sendable {
    let blobs: [StagedBlob]
    let vault: VaultBlobs?

    func discard() {
      for blob in blobs { vault?.discard(blob) }
    }
  }

  private static func stage(_ images: [AccrueRestoreContents.ReceiptImage], in store: VaultStore) async throws(AccrueRestoreError) -> StagedBlobs {
    guard !images.isEmpty else { return StagedBlobs(blobs: [], vault: nil) }
    let vault: VaultBlobs
    do {
      vault = try VaultBlobs(store: store)
    } catch {
      throw .blob(error)
    }
    var staged = [StagedBlob]()
    for image in images {
      do {
        staged.append(try await vault.stage(contentsOf: image.file, as: image.blob))
      } catch {
        StagedBlobs(blobs: staged, vault: vault).discard()
        throw .blob(error)
      }
    }
    return StagedBlobs(blobs: staged, vault: vault)
  }
}
