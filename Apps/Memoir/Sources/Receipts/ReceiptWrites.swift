import Foundation
import MemoirCore
import ShadowCore
import ShadowStore
import ShadowSync

nonisolated enum ReceiptWriteError: Error {
  /// The image could not be kept; nothing was written.
  case blob(BlobError)
  /// The expense was not written; an image already kept is named by nothing, and the sync kernel removes it in time.
  case write(MemoirWriteError)
}

/// A receipt the owner is saving with a new expense: the kept image, and whether they used what was read from it.
nonisolated struct ReceiptAttachment: Sendable, Equatable {
  let photo: ReceiptPhoto
  let scanned: Bool
}

/// memoir-web attaches a receipt only while an expense is first saved (`expense-entry-panel.tsx:316`), as the core keeps a saved expense's receipt fixed.
nonisolated enum ReceiptWrites {
  /// Puts the image first, so the record that names it can never point at nothing, then writes the receipt record, the expense naming it and, when the
  /// owner used the scan, `receipt.scan` in one main-store write. The blob's name goes into the record verbatim, within moments of the put. A budget the
  /// owner moved the expense to (`BudgetPick.movedOverride`) must still be live inside that write.
  static func create(
    _ expense: ExpenseRecord, attaching attachment: ReceiptAttachment?, requiringLive budget: UUID? = nil, blobs: ReceiptBlobs, writer: MemoirWriter
  ) async throws(ReceiptWriteError) -> ExpenseRecord {
    guard let attachment else {
      do {
        return try await writer.write { issuer, transaction in
          try BudgetPick.requireLive(budget, in: transaction)
          return try ExpenseEdits.create(expense, issuer: issuer, in: &transaction).expense
        }
      } catch {
        throw .write(error)
      }
    }
    try await requireLive(budget, in: writer.stores.main)
    let blob: BlobID
    do {
      blob = try await blobs.put(attachment.photo.data)
    } catch {
      throw .blob(error)
    }
    guard let name = BlobName(blob.description) else { throw .blob(.corrupt(blob, reason: "the blob id is not a blob name")) }
    let receipt = ReceiptRecord(id: UUID.v7(at: writer.clock.now()), blob: name, contentType: attachment.photo.contentType, byteCount: attachment.photo.data.count)
    var named = expense
    named.receipt = receipt.id
    let linked = named
    do {
      return try await writer.write { issuer, transaction in
        try BudgetPick.requireLive(budget, in: transaction)
        _ = try receipt.create(in: &transaction)
        let written = try ExpenseEdits.create(linked, source: attachment.scanned ? .ocr : .manual, issuer: issuer, in: &transaction).expense
        if attachment.scanned { try issuer.issue(.receiptScan(ReceiptScan(receiptId: receipt.id)), in: &transaction) }
        return written
      }
    } catch {
      throw .write(error)
    }
  }

  /// A budget deleted since the form opened is refused before the image is kept, so the refusal leaves no image behind; the write checks it again.
  private static func requireLive(_ budget: UUID?, in main: VaultStore) async throws(ReceiptWriteError) {
    guard let budget, budget != HomeBudget.id else { return }
    do throws(StoreError) {
      try await main.read { transaction in
        guard try Budgets.live(in: transaction).budget(budget) != nil else { throw FinanceError.budgetAbsent(budget) }
      }
    } catch {
      throw .write(MemoirWriteError(error))
    }
  }
}
