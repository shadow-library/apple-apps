import Foundation
import ShadowCore
import ShadowStore

extension WriteStamp {
  /// The first day of 2020, for what several devices can each make under the same ids. `key` tells the batches of one purpose apart.
  static func beforeAnyEdit(_ purpose: String, _ key: String) -> WriteStamp {
    WriteStamp(date: Date(timeIntervalSince1970: 1_577_836_800), replica: ReplicaID(derivedID("\(FolioCore.identifier).\(purpose)-stamp", key)))
  }

  /// For what `PageRecovery` makes anew, a day later, so that the clock tells it from anything else.
  static func recovered(_ ref: EntityRef) -> WriteStamp {
    WriteStamp(date: Date(timeIntervalSince1970: recoveredAt), replica: ReplicaID(derivedID("\(FolioCore.identifier).recovered-stamp", ref.key.rawValue)))
  }

  fileprivate static let recoveredAt = 1_577_923_200.0
}

extension HLCTimestamp {
  /// Whether the change was written with a stamp, whose replica id is a derived one, while a device's is made from the time.
  var isStamped: Bool { replica.uuid.uuid.6 >> 4 == 8 }

  /// Whether it was made anew, and so holds what a device that had deleted it did not know of.
  var isRecovered: Bool { isStamped && wallMillis == Int64(WriteStamp.recoveredAt * 1000) }
}
