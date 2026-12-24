import AccrueCore
import Foundation
import ShadowCore
import ShadowStore
import ShadowSync

nonisolated enum ReceiptWriteError: Error {
  /// The image could not be kept; nothing was written.
  case blob(BlobError)
  /// The expense was not written; an image already kept is named by nothing, and the sync kernel removes it in time.
  case write(AccrueWriteError)
}

nonisolated enum ReceiptWrites {
  /// Puts the image first, so the record that names it can never point at nothing, then writes the receipt record and the expense naming it
  /// in one write. The blob's name goes into the record verbatim, within moments of the put. A budget the owner moved the expense to (`BudgetPick.movedOverride`) must still be live inside that write.
  static func create(
    _ expense: ExpenseRecord, attaching photo: ReceiptPhoto?, requiringLive budget: UUID? = nil, blobs: ReceiptBlobs, writer: AccrueWriter
  ) async throws(ReceiptWriteError) -> ExpenseRecord {
    guard let photo else {
      do {
        return try await writer.write { moment, transaction in
          try BudgetPick.requireLive(budget, in: transaction)
          return try ExpenseEdits.create(expense, today: moment.today, in: &transaction)
        }
      } catch {
        throw .write(error)
      }
    }
    let receipt = try await keep(photo, requiringLive: budget, blobs: blobs, writer: writer)
    var named = expense
    named.receipt = receipt.id
    let linked = named
    do {
      return try await writer.write { moment, transaction in
        try BudgetPick.requireLive(budget, in: transaction)
        _ = try receipt.create(in: &transaction)
        return try ExpenseEdits.create(linked, today: moment.today, in: &transaction)
      }
    } catch {
      throw .write(error)
    }
  }

  /// Saves an edit of an expense without a receipt together with its first one, the image kept as in `create`.
  static func update(
    _ id: UUID, attaching photo: ReceiptPhoto, requiringLive budget: UUID? = nil, blobs: ReceiptBlobs, writer: AccrueWriter,
    _ edit: @escaping @Sendable (inout ExpenseRecord) -> Void
  ) async throws(ReceiptWriteError) -> ExpenseRecord {
    let receipt = try await keep(photo, requiringLive: budget, blobs: blobs, writer: writer)
    do {
      return try await writer.write { moment, transaction in
        try BudgetPick.requireLive(budget, in: transaction)
        _ = try ExpenseEdits.update(id, at: moment, in: &transaction) { expense in edit(&expense) }
        _ = try receipt.create(in: &transaction)
        return try ExpenseEdits.attach(receipt: receipt.id, to: id, in: &transaction)
      }
    } catch {
      throw .write(error)
    }
  }

  private static func keep(
    _ photo: ReceiptPhoto, requiringLive budget: UUID?, blobs: ReceiptBlobs, writer: AccrueWriter
  ) async throws(ReceiptWriteError) -> ReceiptRecord {
    try await requireLive(budget, in: writer.store)
    let blob: BlobID
    do {
      blob = try await blobs.put(photo.data)
    } catch {
      throw .blob(error)
    }
    guard let name = BlobName(blob.description) else { throw .blob(.corrupt(blob, reason: "the blob id is not a blob name")) }
    return ReceiptRecord(id: UUID.v7(at: writer.clock.now()), blob: name, contentType: photo.contentType, byteCount: photo.data.count)
  }

  /// A budget deleted since the form opened is refused before the image is kept, so the refusal leaves no image behind; the write checks it again.
  private static func requireLive(_ budget: UUID?, in store: VaultStore) async throws(ReceiptWriteError) {
    guard let budget else { return }
    do throws(StoreError) {
      try await store.read { transaction in
        guard try Budgets.live(in: transaction).budget(budget) != nil else { throw FinanceError.budgetAbsent(budget) }
      }
    } catch {
      throw .write(AccrueWriteError(error))
    }
  }
}
