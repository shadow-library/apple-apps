import Foundation

public struct ReaderLibrary: Sendable {
  public let stores: ReaderStores
  public let device: DeviceID
  public let writes: LibraryWrites
  public let reads: LibraryReads

  private let ordering: any ChapterOrdering
  private let clock: LibraryClock
  private let policy: ProgressPolicy
  private let debounce: ProgressDebounce
  private let autoFinish: Bool

  public init(
    stores: ReaderStores, device: DeviceID, clock: @escaping LibraryClock, presence: any ContentPresence = NoContent(), ordering: any ChapterOrdering = NoContent(),
    policy: ProgressPolicy = .standard, debounce: ProgressDebounce = .standard, autoFinish: Bool = false, makeID: @escaping @Sendable () -> UUID = { UUID() }
  ) {
    self.stores = stores
    self.device = device
    self.ordering = ordering
    self.clock = clock
    self.policy = policy
    self.debounce = debounce
    self.autoFinish = autoFinish
    writes = LibraryWrites(stores: stores, clock: clock, makeID: makeID)
    reads = LibraryReads(stores: stores, device: device, presence: presence, ordering: ordering, policy: policy)
  }

  public func recorder(for novel: NovelID) -> ProgressRecorder {
    ProgressRecorder(novel: novel, device: device, stores: stores, ordering: ordering, clock: clock, policy: policy, debounce: debounce, autoFinish: autoFinish)
  }
}
