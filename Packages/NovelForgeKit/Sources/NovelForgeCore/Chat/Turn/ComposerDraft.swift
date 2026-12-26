import Foundation
import GRDB
import ShadowStore

/// What the author typed into a chat's composer and has not sent, with the comments attached to it.
public struct ComposerDraft: Codable, Equatable, Sendable {
  public struct Passage: Codable, Equatable, Sendable {
    public let passage: ChatTurnPassage
    public let firstParagraph: Int
    public let lastParagraph: Int

    public init(passage: ChatTurnPassage, firstParagraph: Int, lastParagraph: Int) {
      self.passage = passage
      self.firstParagraph = firstParagraph
      self.lastParagraph = lastParagraph
    }
  }

  public static let empty = ComposerDraft(text: "", passages: [])

  public let text: String
  public let passages: [Passage]

  public init(text: String, passages: [Passage]) {
    self.text = text
    self.passages = passages
  }

  public var isEmpty: Bool { text.isEmpty && passages.isEmpty }
}

public enum ComposerDraftOwner: Hashable, Sendable {
  case session(UUID)
  /// The novel's opening composer, before a chat exists.
  case opening

  fileprivate func key(novel: UUID) -> UUID {
    switch self {
    case .session(let session): session
    case .opening: novel
    }
  }

  fileprivate var session: UUID? {
    guard case .session(let session) = self else { return nil }
    return session
  }
}

enum LocalComposerDrafts {
  static let table = "nf_local_composer_draft"
  private static let definition = """
    CREATE TABLE IF NOT EXISTS nf_local_composer_draft (owner BLOB NOT NULL PRIMARY KEY, novel BLOB NOT NULL, session BLOB, draft BLOB NOT NULL) STRICT, WITHOUT ROWID
    """

  static func keep(_ draft: ComposerDraft, for owner: ComposerDraftOwner, novel: UUID, in database: Database) throws(StoreError) {
    try execute {
      guard !draft.isEmpty else {
        guard try database.tableExists(table) else { return }
        return try database.execute(sql: "DELETE FROM \(table) WHERE owner = ?", arguments: [owner.key(novel: novel)])
      }
      try database.execute(sql: definition)
      try database.execute(
        sql: "INSERT OR REPLACE INTO \(table) (owner, novel, session, draft) VALUES (?, ?, ?, ?)",
        arguments: [owner.key(novel: novel), novel, owner.session, try JSONEncoder().encode(draft)])
    }
  }

  /// Nil for a draft this version cannot read, which stays until the next one replaces it.
  static func draft(for owner: ComposerDraftOwner, novel: UUID, in database: Database) throws(StoreError) -> ComposerDraft? {
    try execute {
      guard try database.tableExists(table) else { return nil }
      let data = try Data.fetchOne(database, sql: "SELECT draft FROM \(table) WHERE owner = ?", arguments: [owner.key(novel: novel)])
      return data.flatMap { try? JSONDecoder().decode(ComposerDraft.self, from: $0) }
    }
  }

  static func forget(session: UUID, in database: Database) throws(StoreError) {
    try forget(where: "session = ?", session, in: database)
  }

  static func forget(novel: UUID, in database: Database) throws(StoreError) {
    try forget(where: "novel = ?", novel, in: database)
  }

  private static func forget(where condition: String, _ id: UUID, in database: Database) throws(StoreError) {
    try execute {
      guard try database.tableExists(table) else { return }
      try database.execute(sql: "DELETE FROM \(table) WHERE \(condition)", arguments: [id])
    }
  }

  private static func execute<T>(_ body: () throws -> T) throws(StoreError) -> T {
    do {
      return try body()
    } catch {
      throw StoreError(projecting: error)
    }
  }
}

extension VaultStore {
  /// Keeps an unsent message on this device only; an empty one forgets what was kept, and one for a deleted chat is not kept.
  public func keepComposerDraft(_ draft: ComposerDraft, for owner: ComposerDraftOwner, novel: UUID) async throws(StoreError) {
    try await write { transaction in
      let deleted = try Self.isDeleted(owner, in: transaction)
      if !deleted { try LocalComposerDrafts.keep(draft, for: owner, novel: novel, in: transaction.database) }
    }
  }

  public func composerDraft(for owner: ComposerDraftOwner, novel: UUID) async throws(StoreError) -> ComposerDraft? {
    try await read { transaction in try LocalComposerDrafts.draft(for: owner, novel: novel, in: transaction.database) }
  }

  private static func isDeleted(_ owner: ComposerDraftOwner, in transaction: borrowing WriteTransaction) throws(StoreError) -> Bool {
    guard let session = owner.session else { return false }
    return try ChatLocalCleanup.isRemoved(session, in: transaction)
  }
}
