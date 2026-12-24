import ShadowSync

/// One of the places a storage can keep a vault in, such as a folder of a drive or an iCloud zone, and what it holds.
public struct VaultPlace: Sendable, Equatable {
  public enum Purpose: Sendable, Equatable {
    case joining
    case moving
  }

  /// How a device new to the vault prefers the places that hold one, least first.
  enum Use: Int, Comparable {
    case unrecognized
    /// A vault nobody synced at yet: just made, or the copy a move that was given up left.
    case unused
    /// The vault moved away and left its notice.
    case left
    case inUse

    static func < (lhs: Use, rhs: Use) -> Bool { lhs.rawValue < rhs.rawValue }
  }

  static let gap = 3

  public let settings: SyncProviderSettings
  public let discovery: VaultDiscovery
}
