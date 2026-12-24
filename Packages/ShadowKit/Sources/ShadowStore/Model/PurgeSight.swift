import ShadowCore

/// What a purge says was there when it was made: the newest clock of each replica among what the entity held. The changes of a replica reach every device in their
/// order, so a later clock of one is a change the purging device did not have.
struct PurgeSight: Sendable, Equatable {
  private static let member = "seen"

  let newest: [ReplicaID: HLCTimestamp]

  init(_ clocks: some Sequence<HLCTimestamp>) {
    newest = Dictionary(clocks.map { ($0.replica, $0) }) { max($0, $1) }
  }

  init?(fields: [String: JSONValue]) {
    guard fields.count == 1, let value = fields[Self.member] else { return nil }
    self.init(json: value)
  }

  init?(json: JSONValue) {
    guard case .array(let texts) = json else { return nil }
    self.init(texts.compactMap { $0.stringValue.flatMap(HLCTimestamp.init) })
    guard json == self.json else { return nil }
  }

  var json: JSONValue { .array(newest.values.sorted().map { .string($0.description) }) }
  var fields: [String: JSONValue] { [Self.member: json] }

  func covers(_ clock: HLCTimestamp) -> Bool { newest[clock.replica].map { clock <= $0 } ?? false }

  func joined(with other: PurgeSight) -> PurgeSight { PurgeSight(Array(newest.values) + other.newest.values) }
}

extension ChangeRecord {
  /// A purge with members other than these is one a newer build wrote.
  var isPlainPurge: Bool { kind == .purge && (fields.isEmpty || PurgeSight(fields: fields) != nil) }
}
