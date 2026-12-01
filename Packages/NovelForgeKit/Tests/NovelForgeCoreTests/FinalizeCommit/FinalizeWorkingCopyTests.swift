import Foundation
import ShadowCore
import ShadowStore
import Testing

@testable import NovelForgeCore

/// An autosave inside the fold window of an unapproved hand edit is held in this device's working copy (draft-save.ts:206); approving or finalizing acts on
/// the text the author sees, never on the head beneath it.
@Suite("Finalize and approve over this device's working copy", TestTimeLimit.standard)
struct FinalizeWorkingCopyTests {
  private static let edited = "Mine, typed after the last save."

  /// A hand-edited head with a summary, and this device's later edit held over it in the fold window.
  private func heldCopy() async throws -> (book: ChapterBook, head: String) {
    let book = try await ChapterBook.make()
    let head = try await book.draft(1)
    book.clock.advance(by: 30)
    #expect(try await book.save(1, Self.edited, summary: "It turns.", base: head) == .held(base: head))
    return (book, head)
  }

  @Test func shouldRefuseToFinalizeTheHeadWhileThisDeviceHoldsUnsavedEditsOverIt() async throws {
    let (book, head) = try await heldCopy()
    // the head approved as it stands, as another device approves it
    try await book.approve(1)
    try await book.reviewRead(1)

    await #expect(throws: DomainError.draftNotApproved(1)) { try await book.store.finalizeChapter(novel: book.novel, chapter: 1) }
    #expect(try await book.final(1) == nil)
    #expect(try await book.workingCopy(1)?.content.body == Self.edited)
    #expect(try await book.head(1) == head)
  }

  @Test func shouldRefuseAFinalizeOnApprovalOverUnsavedEdits() async throws {
    let (book, _) = try await heldCopy()
    try await book.approve(1)
    try await book.reviewRead(1)
    await book.expect(.draftNotApproved(1), book.commit(1, by: .approval))
    #expect(try await book.final(1) == nil)
  }

  @Test func shouldFinalizeOnceTheHeldEditsAreTheHeadsOwnText() async throws {
    let (book, head) = try await heldCopy()
    let (novel, content) = (book.novel, try #require(try await book.draftContent(1)))
    try await book.run { transaction in try DraftWorkingCopy(novel: novel, chapter: 1, base: head, content: content).save(in: transaction.database) }
    try await book.approve(1)
    try await book.reviewRead(1)
    #expect(try await book.store.finalizeChapter(novel: novel, chapter: 1) == 1)
    #expect(try await book.final(1)?.canon.draftRevision == head)
  }

  @Test func shouldApproveTheHeldEditsTheAuthorSeesRatherThanTheHeadBeneathThem() async throws {
    let (book, head) = try await heldCopy()
    let approval = try await book.store.approveChapter(novel: book.novel, chapter: 1, revision: head)
    let approved = try #require(try await book.approvals(1).first { $0.id == approval.id })
    #expect(approved.draftRevision != head)
    #expect(approved.draftRevision == (try await book.head(1)))
    #expect(try await book.draftContent(1)?.body == Self.edited)
    #expect(try await book.workingCopy(1) == nil)
  }
}
