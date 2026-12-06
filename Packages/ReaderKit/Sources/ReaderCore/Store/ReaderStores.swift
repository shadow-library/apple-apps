import Foundation
import ShadowStore
import ShadowSync

public struct ReaderStores: Sendable {
  public let main: VaultStore
  public let content: VaultStore

  public static func open(in vault: ReaderVault, wallClock: @escaping @Sendable () -> Date = { Date() }) throws(StoreError) -> ReaderStores {
    ReaderStores(main: try ReaderStore.open(.main, in: vault, wallClock: wallClock), content: try ReaderStore.open(.content, in: vault, wallClock: wallClock))
  }

  public static func openInMemory(wallClock: @escaping @Sendable () -> Date = { Date() }) throws(StoreError) -> ReaderStores {
    ReaderStores(main: try ReaderStore.openInMemory(.main, wallClock: wallClock), content: try ReaderStore.openInMemory(.content, wallClock: wallClock))
  }

  public func store(_ kind: ReaderStoreKind) -> VaultStore {
    switch kind {
    case .main: main
    case .content: content
    }
  }

  public func store(for kind: ReaderKind) -> VaultStore {
    store(kind.store)
  }

  public func blobs(_ kind: ReaderStoreKind) throws(BlobError) -> VaultBlobs {
    try VaultBlobs(store: store(kind))
  }
}
