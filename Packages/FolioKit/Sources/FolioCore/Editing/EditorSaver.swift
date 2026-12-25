import Foundation
import ShadowCore
import ShadowStore

/// The way between an editor and the workspace: opens a page, writes what was edited and passes on what other devices and windows wrote.
public struct EditorSaver: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Throws `absent` for a page that is not there.
  public func open(_ page: PageID) async throws(FolioError) -> EditorState {
    let workspace = workspace
    let (stored, folded) = try await workspace.reading { transaction, mark in
      let reads = IndexReads(transaction)
      guard try reads.page(page) != nil else { throw FolioError.absent(page.ref) }
      return (StoredBlocks(try reads.blocks(of: page), mark: mark), try FoldStore.folded(on: page, in: reads))
    }
    return EditorState(stored, folded: folded) { (workspace.moment().newID() as BlockID).uuid }
  }

  /// The page's blocks now and after every write to blocks, for `EditorState.rebase`. Ends with `absent` once the page is gone.
  public func changes(of page: PageID) -> AsyncThrowingStream<StoredBlocks, any Error> {
    let store = workspace.store
    return store.observeReads(writingTo: [IndexTable.name(of: .block)]) { transaction in
      let reads = IndexReads(transaction)
      guard try reads.page(page) != nil else { throw FolioError.absent(page.ref) }
      return StoredBlocks(try reads.blocks(of: page), mark: ReadingMark(replica: store.replica.description, sequence: try transaction.lastSequence()))
    }
  }

  /// Writes what a save took from the editor, in one transaction. Hand the receipt to `committed`, or call `commitFailed` when this throws.
  public func save(_ commit: PendingCommit) async throws(FolioError) -> CommitReceipt {
    let store = workspace.store
    return try await workspace.write { moment, transaction in
      var receipt = try BlockWrites.commit(commit.edited, from: commit.base, at: moment, in: &transaction)
      receipt.mark = ReadingMark(replica: store.replica.description, sequence: try transaction.nextSequence - 1)
      return receipt
    }
  }

  /// Keeps an editor's words when another device deleted its page for good before they were saved: they go into the page made anew of it, which this makes from the
  /// editor and what is known of the page where nothing else of it was lost. Returns that page; nil for one deleted on this device, whose words the owner let go.
  @discardableResult
  public func rescue(_ editor: EditorState, of page: PageRecord?) async throws(FolioError) -> PageID? {
    try await PageRecovery(workspace: workspace).run()
    let (edited, base) = (editor.tree, editor.base)
    return try await workspace.write { moment, transaction in try PageRecovery.rescue(edited, from: base, of: page, at: moment, in: &transaction) }
  }
}

extension FolioWorkspace {
  fileprivate func reading<Value: Sendable>(_ body: @Sendable (ReadTransaction, ReadingMark) throws -> Value) async throws(FolioError) -> Value {
    let store = store
    do throws(StoreError) {
      return try await store.read { transaction in
        try body(transaction, ReadingMark(replica: store.replica.description, sequence: try transaction.lastSequence()))
      }
    } catch {
      throw .wrapping(error)
    }
  }
}
