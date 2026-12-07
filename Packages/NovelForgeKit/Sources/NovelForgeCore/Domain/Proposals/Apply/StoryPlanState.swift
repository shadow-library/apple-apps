import Foundation
import GRDB
import ShadowCore
import ShadowStore

enum StoryPlanState {
  static func upsertVolume(_ upsert: VolumeUpsert, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let key = upsert.volumeKey
    let presence = try handlerDomain("volume:\(key)", VolumeRecord.ref(novel: novel, volume: key)) { () throws(DomainError) in
      try transaction.presence(VolumeRecord.ref(novel: novel, volume: key), as: VolumeRecord.self)
    }
    guard case .live(let existing) = presence else {
      if upsert.ordinal == nil { try requireStoryReadable(VolumeRecord.self, novel: novel, in: transaction) }
      try handlerDomain { () throws(DomainError) in
        try Volumes.create(novel: novel, volume: key, ordinal: upsert.ordinal, title: upsert.title, objective: upsert.objective, body: upsert.body, in: &transaction)
      }
      return HandlerOutcome(inverse: StoryRestore.volumeRemoval(key).json, planEdits: [try writtenVolume(key, novel: novel, in: transaction)])
    }
    var changes = VolumeChanges()
    if let ordinal = upsert.ordinal { changes.ordinal = .set(ordinal) }
    if let title = upsert.title { changes.title = .set(title) }
    if let objective = upsert.objective { changes.objective = .set(objective) }
    if let body = upsert.body { changes.body = .set(body) }
    try handlerDomain { () throws(DomainError) in try Volumes.edit(novel: novel, volume: key, changes, in: &transaction) }
    return HandlerOutcome(inverse: VolumeRestore(existing, key: key).json, planEdits: [.volume(storyKey(key), ordinal: upsert.ordinal ?? existing.ordinal)])
  }

  /// A removed volume comes back as it was, its met goal included, so the active volume does not move; every case is one write of the captured content.
  static func restoreVolume(_ restore: VolumeRestore, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let key = restore.volume
    let ref = VolumeRecord.ref(novel: novel, volume: key)
    let presence = try handlerDomain("volume:\(key)", ref) { () throws(DomainError) in try transaction.presence(ref, as: VolumeRecord.self) }
    let edits: [PlanOverlay.Edit] = [.volume(storyKey(key), ordinal: restore.ordinal)]
    switch presence {
    case .live(let existing):
      var edit = VolumeEdit()
      edit.ordinal = .set(restore.ordinal)
      edit.title = .set(restore.title)
      edit.objective = .set(restore.objective)
      edit.body = .set(restore.body)
      try handlerDomain { () throws(DomainError) in try transaction.edit(VolumeRecord.self, ref, edit.fields) }
      return HandlerOutcome(inverse: VolumeRestore(existing, key: key).json, planEdits: edits)
    case .removed(var removed):
      removed.ordinal = restore.ordinal
      removed.title = restore.title
      removed.objective = restore.objective
      removed.body = restore.body
      try handlerDomain { () throws(DomainError) in try transaction.restore(removed) }
    case .absent:
      try handlerDomain { () throws(DomainError) in try transaction.requireNovel(novel) }
      let record = VolumeRecord(novel: novel, volume: key, ordinal: restore.ordinal, title: restore.title, objective: restore.objective, body: restore.body)
      try handlerDomain { () throws(DomainError) in try transaction.create(record) }
    }
    return HandlerOutcome(inverse: StoryRestore.volumeRemoval(key).json, planEdits: edits)
  }

  static func removeVolume(_ key: String, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let presence = try handlerDomain("volume:\(key)", VolumeRecord.ref(novel: novel, volume: key)) { () throws(DomainError) in
      try transaction.presence(VolumeRecord.ref(novel: novel, volume: key), as: VolumeRecord.self)
    }
    guard case .live(let existing) = presence else { throw .domain(.volumeNotFound(key)) }
    try requireStoryReadable(ChapterPlanRecord.self, novel: novel, in: transaction)
    try handlerDomain { () throws(DomainError) in try Volumes.remove(novel: novel, volume: key, in: &transaction) }
    return HandlerOutcome(inverse: VolumeRestore(existing, key: key).json, planEdits: [.volumeRemoved(storyKey(key))])
  }

  static func upsertMilestone(_ upsert: MilestoneUpsert, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let key = upsert.milestoneKey
    let presence = try handlerDomain("milestone:\(key)", MilestoneRecord.ref(novel: novel, milestone: key)) { () throws(DomainError) in
      try transaction.presence(MilestoneRecord.ref(novel: novel, milestone: key), as: MilestoneRecord.self)
    }
    let subject: String?? =
      switch upsert.subjectEntityKey {
      case .omitted: nil
      case .null: .some(nil)
      case .set(let named): .some(trimmedOrNil(named))
      }
    guard case .live(let existing) = presence else {
      guard let label = trimmedOrNil(upsert.label) else { throw .refused(.notAllowed) }
      let kind = StoredEnum.known(upsert.kind ?? .custom)
      try handlerDomain { () throws(DomainError) in
        try Milestones.create(novel: novel, milestone: key, label: label, subject: subject ?? nil, kind: kind, in: &transaction)
      }
      return HandlerOutcome(inverse: StoryRestore.milestoneRemoval(key).json, planEdits: [.milestone(storyKey(key))])
    }
    var changes = MilestoneChanges()
    changes.label = trimmedOrNil(upsert.label)
    if let subject, !sameText(subject, existing.subject) { changes.subject = .set(subject) }
    changes.kind = upsert.kind.map(StoredEnum.known)
    if !changes.isEmpty { try handlerDomain { () throws(DomainError) in try Milestones.edit(novel: novel, milestone: key, changes, in: &transaction) } }
    return HandlerOutcome(inverse: MilestoneRestore(existing, key: key).json, planEdits: [.milestone(storyKey(key))])
  }

  static func restoreMilestone(_ restore: MilestoneRestore, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let key = restore.milestone
    let ref = MilestoneRecord.ref(novel: novel, milestone: key)
    let presence = try handlerDomain("milestone:\(key)", ref) { () throws(DomainError) in try transaction.presence(ref, as: MilestoneRecord.self) }
    let record = MilestoneRecord(novel: novel, milestone: key, label: restore.label, subject: restore.subject, kind: restore.kind)
    switch presence {
    case .live(let existing):
      var edit = MilestoneEdit()
      edit.label = .set(restore.label)
      edit.subject = .set(restore.subject)
      edit.kind = .set(restore.kind)
      try handlerDomain { () throws(DomainError) in try transaction.edit(MilestoneRecord.self, ref, edit.fields) }
      return HandlerOutcome(inverse: MilestoneRestore(existing, key: key).json, planEdits: [.milestone(storyKey(key))])
    case .removed: try handlerDomain { () throws(DomainError) in try transaction.restore(record) }
    case .absent:
      try handlerDomain { () throws(DomainError) in try transaction.requireNovel(novel) }
      try handlerDomain { () throws(DomainError) in try transaction.create(record) }
    }
    return HandlerOutcome(inverse: StoryRestore.milestoneRemoval(key).json, planEdits: [.milestone(storyKey(key))])
  }

  static func removeMilestone(_ key: String, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    try requireStoryReadable(ChapterPlanRecord.self, novel: novel, in: transaction)
    try requireStoryReadable(SecretRecord.self, novel: novel, in: transaction)
    let references = try handlerDomain { () throws(DomainError) in try Milestones.references(to: storyKey(key), novel: novel, in: transaction) }
    guard references.isEmpty else { throw .domain(.milestoneReferenced(milestone: storyKey(key), references: references)) }
    let presence = try handlerDomain("milestone:\(key)", MilestoneRecord.ref(novel: novel, milestone: key)) { () throws(DomainError) in
      try transaction.presence(MilestoneRecord.ref(novel: novel, milestone: key), as: MilestoneRecord.self)
    }
    guard case .live(let existing) = presence else { throw .domain(.milestoneNotFound(key)) }
    try handlerDomain { () throws(DomainError) in try Milestones.remove(novel: novel, milestone: key, in: &transaction) }
    return HandlerOutcome(inverse: MilestoneRestore(existing, key: key).json, planEdits: [.milestoneRemoved(storyKey(key))])
  }

  static func upsertFact(_ upsert: FactUpsert, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let key = upsert.factKey
    let presence = try handlerDomain("fact:\(key)", SecretRecord.ref(novel: novel, secret: key)) { () throws(DomainError) in
      try transaction.presence(SecretRecord.ref(novel: novel, secret: key), as: SecretRecord.self)
    }
    var existing: SecretRecord?
    if case .live(let record) = presence { existing = record }
    guard let text = upsert.body ?? existing?.text else { throw .refused(.notAllowed) }
    let changes = SecretChanges(
      subjects: upsert.subjects.map { .set($0) } ?? .keep, constraintNote: upsert.constraintNote.map { .set($0) } ?? .keep,
      writerNote: upsert.writerNote.map { .set($0) } ?? .keep, terms: upsert.terms.map { .set($0) } ?? .keep, allowedClues: change(upsert.allowedClues),
      revealChapter: change(upsert.revealChapter), unlock: try change(upsert.unlock, field: "unlock") { unlockJSON($0).storable })
    try handlerDomain { () throws(DomainError) in try Secrets.upsert(novel: novel, secret: key, text: text, changes, in: &transaction) }
    let inverse = existing.map { StoryRestore.fact(FactRestore($0, key: key)) } ?? .factRemoval(key)
    return HandlerOutcome(inverse: inverse.json, planEdits: [try written(key, novel: novel, in: transaction)])
  }

  static func restoreFact(_ restore: FactRestore, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let key = restore.fact
    let ref = SecretRecord.ref(novel: novel, secret: key)
    let presence = try handlerDomain("fact:\(key)", ref) { () throws(DomainError) in try transaction.presence(ref, as: SecretRecord.self) }
    var current: SecretRecord?
    if case .live(let record) = presence { current = record }
    let inverse = current.map { StoryRestore.fact(FactRestore($0, key: key)) } ?? .factRemoval(key)
    switch presence {
    case .live(let record):
      try handlerDomain { () throws(DomainError) in try Secrets.requireNoGiveaways(before: record, after: restoring(record, restore)) }
      try handlerDomain { () throws(DomainError) in try transaction.edit(SecretRecord.self, ref, restored(record, restore).fields) }
    case .removed(let record):
      try handlerDomain { () throws(DomainError) in try Secrets.requireNoGiveaways(before: nil, after: restoring(record, restore)) }
      try handlerDomain { () throws(DomainError) in try transaction.restore(restoring(record, restore)) }
    case .absent:
      try handlerDomain { () throws(DomainError) in try transaction.requireNovel(novel) }
      let created = restoring(SecretRecord(novel: novel, secret: key, text: restore.text), restore)
      try handlerDomain { () throws(DomainError) in try Secrets.requireNoGiveaways(before: nil, after: created) }
      try handlerDomain { () throws(DomainError) in try transaction.create(created) }
    }
    return HandlerOutcome(inverse: inverse.json, planEdits: [try written(key, novel: novel, in: transaction)])
  }

  static func removeFact(_ key: String, novel: UUID, in transaction: inout WriteTransaction) throws(ApplyError) -> HandlerOutcome {
    let presence = try handlerDomain("fact:\(key)", SecretRecord.ref(novel: novel, secret: key)) { () throws(DomainError) in
      try transaction.presence(SecretRecord.ref(novel: novel, secret: key), as: SecretRecord.self)
    }
    guard case .live(let existing) = presence else { throw .domain(.secretNotFound(key)) }
    try requireUnledgered(existing.secret, novel: novel, in: transaction)
    try handlerDomain { () throws(DomainError) in try Secrets.remove(novel: novel, secret: key, in: &transaction) }
    return HandlerOutcome(inverse: FactRestore(existing, key: key).json, planEdits: [.factRemoved(storyKey(key))])
  }

  /// The ledger as reconciled at the transaction's start; a standing fault that may hide one of the novel's rows refuses, a per-entry one included.
  private static func requireUnledgered(_ key: String, novel: UUID, in transaction: borrowing WriteTransaction) throws(ApplyError) {
    let table = CharacterKnowledgeEntry.databaseTableName
    let ledgered = try handlerDomain { () throws(DomainError) in
      try transaction.sql { database -> Bool? in
        guard try database.tableExists(table) else { return nil }
        if try database.tableExists(ProjectionFaults.table) {
          guard ReadFaults(novel: novel, reading: [table], from: try FaultRows(in: database)).relevant.isEmpty else { return nil }
        }
        return try CharacterKnowledgeEntry.filter(Column("novel") == novel && Column("fact") == key).fetchCount(database) > 0
      }
    }
    guard let ledgered else { throw .refused(.ledgerUnavailable(fact: key)) }
    guard !ledgered else { throw .refused(.ledgered(fact: key)) }
  }

  private static func writtenVolume(_ key: String, novel: UUID, in transaction: borrowing WriteTransaction) throws(ApplyError) -> PlanOverlay.Edit {
    let reading = try handlerStore { () throws(StoreError) in try VolumeRecord.read(novel: novel, volume: key, in: transaction) }
    guard case .readable(let entry) = reading, !entry.isRemoved else { throw .unreadable(ref: "volume:\(key)") }
    return .volume(entry.record.volume, ordinal: entry.record.ordinal)
  }

  /// The fact as the plan world reads it once written; the reveal rule judges plans against facts, never against what a chapter disclosed.
  private static func written(_ key: String, novel: UUID, in transaction: borrowing WriteTransaction) throws(ApplyError) -> PlanOverlay.Edit {
    let reading = try handlerStore { () throws(StoreError) in try SecretRecord.read(novel: novel, secret: key, in: transaction) }
    guard case .readable(let entry) = reading, !entry.isRemoved else { throw .unreadable(ref: "fact:\(key)") }
    return .fact(DisclosureFact(secret: entry.record, disclosedInChapter: nil))
  }

  private static func restored(_ record: SecretRecord, _ restore: FactRestore) -> SecretEdit {
    let target = restoring(record, restore)
    var edit = SecretEdit()
    edit.text = .set(target.text)
    edit.subjects = .set(target.subjects)
    edit.constraintNote = .set(target.constraintNote)
    edit.writerNote = .set(target.writerNote)
    edit.cluesAndTerms = .set(target.cluesAndTerms)
    edit.revealChapter = .set(target.revealChapter)
    edit.unlock = .set(target.unlock)
    return edit
  }

  private static func restoring(_ record: SecretRecord, _ restore: FactRestore) -> SecretRecord {
    var record = record
    record.text = restore.text
    record.subjects = restore.subjects
    record.constraintNote = restore.constraintNote
    record.writerNote = restore.writerNote
    record.revealChapter = restore.revealChapter
    record.unlock = restore.unlock
    var cluesAndTerms = record.cluesAndTerms ?? CluesAndTerms()
    cluesAndTerms.clues = restore.allowedClues
    cluesAndTerms.terms = restore.terms
    record.cluesAndTerms = cluesAndTerms.clues == nil && cluesAndTerms.terms == nil && cluesAndTerms.unrecognised.isEmpty ? nil : cluesAndTerms
    return record
  }

  private static func change<Value: Sendable & Equatable>(_ value: OpValue<Value>) -> FieldChange<Value?> where Value: JSONWritable {
    switch value {
    case .omitted: .keep
    case .null: .set(nil)
    case .set(let given): .set(given)
    }
  }

  /// A value the vault cannot hold as given is refused, never written as a cleared field.
  private static func change<Value: Sendable & Equatable, Stored: JSONWritable & Equatable>(
    _ value: OpValue<Value>, field: String, _ convert: (Value) -> Stored?
  ) throws(ApplyError) -> FieldChange<Stored?> {
    switch value {
    case .omitted: return .keep
    case .null: return .set(nil)
    case .set(let given):
      guard let stored = convert(given) else { throw .refused(.unstorable(field: field)) }
      return .set(stored)
    }
  }
}

private func storyKey(_ key: String) -> String {
  key.precomposedStringWithCanonicalMapping
}
