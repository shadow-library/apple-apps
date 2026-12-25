import Foundation
import ShadowCore

public struct ReplicaUploadHistory: Sendable, Equatable {
  public var segments: Set<StreamPoint>
  public var bases: Set<StreamPoint>

  public init(segments: Set<StreamPoint> = [], bases: Set<StreamPoint> = []) {
    self.segments = segments
    self.bases = bases
  }

  init(listed: [ObjectKey]) {
    self.init()
    for key in listed {
      switch VaultPath.classify(key) {
      case .segment(_, _, let last, let tag): segments.insert(StreamPoint(last: last, tag: tag))
      case .basePart(_, let upTo, let tag, _, _): bases.insert(StreamPoint(last: upTo, tag: tag))
      default: continue
      }
    }
  }

  func contains(_ other: ReplicaUploadHistory) -> Bool {
    segments.isSuperset(of: other.segments) && bases.isSuperset(of: other.bases)
  }
}

public struct ReplicaSelfCheckInput: Sendable, Equatable {
  public var replica: ReplicaID
  public var marker: DeviceMarkerStatus
  public var isRetired: Bool
  public var listed: [ObjectKey]
  public var history: ReplicaUploadHistory
  /// The owner attached the database here, and the listing lacks a file it sent and never deleted.
  public var isAtAnotherCopy: Bool

  public init(
    replica: ReplicaID, marker: DeviceMarkerStatus, isRetired: Bool, listed: [ObjectKey], history: ReplicaUploadHistory, isAtAnotherCopy: Bool = false
  ) {
    self.replica = replica
    self.marker = marker
    self.isRetired = isRetired
    self.listed = listed
    self.history = history
    self.isAtAnotherCopy = isAtAnotherCopy
  }
}

public enum RemintReason: Sendable, Equatable {
  case markerMissing
  case markerNamesOther(ReplicaID)
  case retired
  case unknownSegment(StreamPoint)
  case unknownBase(StreamPoint)
  case unknownObject(ObjectKey)
  case clockCorrected
  /// A file under `found`'s prefix carries a change stamped with this replica's id, so another writer shares it.
  case replicaCollision(found: ReplicaID)
  /// The database syncs with another copy of its vault than before, after a move or because the owner attached it there, and continues as a new replica.
  case vaultMoved
  /// The database was attached to another vault than its last, where it continues as a new replica and sends everything it holds.
  case vaultChanged
}

public enum ReplicaSelfCheckVerdict: Sendable, Equatable {
  case pass
  case postpone
  case remint(RemintReason)
}

public enum ReplicaSelfCheck {
  public static func evaluate(_ input: ReplicaSelfCheckInput) -> ReplicaSelfCheckVerdict {
    switch input.marker {
    case .unreadable: return .postpone
    // Whatever else is wrong, this re-mint sends everything the others would.
    case _ where input.isAtAnotherCopy: return .remint(.vaultMoved)
    case .missing: return .remint(.markerMissing)
    case .other(let replica): return .remint(.markerNamesOther(replica))
    case .matches: break
    }
    if input.isRetired { return .remint(.retired) }
    let failures = input.listed.compactMap { key in reason(for: key, input: input).map { (key: key, reason: $0) } }
    guard let first = failures.min(by: { $0.key < $1.key }) else { return .pass }
    return .remint(first.reason)
  }

  private static func reason(for key: ObjectKey, input: ReplicaSelfCheckInput) -> RemintReason? {
    switch VaultPath.classify(key) {
    case .manifest(let replica) where replica == input.replica:
      return nil
    case .segment(let replica, _, let last, let tag) where replica == input.replica:
      let point = StreamPoint(last: last, tag: tag)
      return input.history.segments.contains(point) ? nil : .unknownSegment(point)
    case .basePart(let replica, let upTo, let tag, _, _) where replica == input.replica:
      let point = StreamPoint(last: upTo, tag: tag)
      return input.history.bases.contains(point) ? nil : .unknownBase(point)
    default:
      return .unknownObject(key)
    }
  }
}
