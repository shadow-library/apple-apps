import Foundation
import ShadowCore
import ShadowStore

extension WriteStamp {
  /// The first day of 2020, for what several devices can each make under the same ids. `key` tells the batches of one purpose apart.
  static func beforeAnyEdit(_ purpose: String, _ key: String) -> WriteStamp {
    WriteStamp(date: Date(timeIntervalSince1970: 1_577_836_800), replica: ReplicaID(derivedID("\(FolioCore.identifier).\(purpose)-stamp", key)))
  }
}
