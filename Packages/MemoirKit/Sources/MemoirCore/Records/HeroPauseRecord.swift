import Foundation
import ShadowCore
import ShadowStore

/// A span Hero was off for: from the account's day it was turned off through the day it came back on, both counted as off, `through` nil while it is
/// still off. Written only by `ModuleChanges` (`HeroPauses`); two devices turning Hero off on one day share one pause.
public struct HeroPauseRecord: NaturalKeyRecord {
  public static let kind = MemoirKind.heroPause

  public let from: LocalDate
  public var through: LocalDate?

  public init(from: LocalDate, through: LocalDate?) {
    self.from = from
    self.through = through
  }

  public init(key: MemoirKey, reading reader: MemberReader<HeroPauseField>) throws(MemoirUnreadable) {
    guard case .heroPause(let from) = key else { throw .identity(key.ref) }
    self.init(from: from, through: try reader.optional(.through))
  }

  public var key: MemoirKey { .heroPause(from: from) }

  public var members: RecordMembers<HeroPauseField> {
    var members = RecordMembers<HeroPauseField>()
    members.put(.through, through)
    return members
  }

  /// Whether Hero was off on any day from `start` through `end`; a pause still open lasts through `today`.
  public func overlaps(from start: LocalDate, through end: LocalDate, today: LocalDate) -> Bool {
    from <= end && (through ?? max(today, from)) >= start
  }
}
