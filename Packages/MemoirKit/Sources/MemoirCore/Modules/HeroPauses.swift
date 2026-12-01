import Foundation
import ShadowCore
import ShadowStore

/// How a module change moves the pauses Hero was off for: one begins on the day Hero turns off, and the open ones end on the day it comes back on.
public enum HeroPauseChange: Sendable, Equatable {
  case began(LocalDate)
  case ended(LocalDate)
}

/// The only writer of `HeroPauseRecord`, inside `ModuleChanges`' main-store write.
enum HeroPauses {
  /// Opens the pause starting on `day`, or opens again the one that already does (Hero turned off, on and off again on one day).
  static func begin(on day: LocalDate, in transaction: inout WriteTransaction) throws(MemoirRecordError) {
    try write(HeroPauseRecord(from: day, through: nil), in: &transaction)
  }

  /// Ends every open pause on `day`, or on its first day when a clock behind it sees `day` earlier. With none open, as when Hero went off on a device
  /// that wrote no pause, Hero counts as off on `day` itself, the one day this device knows it was.
  static func end(on day: LocalDate, in transaction: inout WriteTransaction) throws(MemoirRecordError) {
    let open = try self.open(in: transaction)
    guard !open.isEmpty else { return try write(HeroPauseRecord(from: day, through: day), in: &transaction) }
    for pause in open { _ = try HeroPauseRecord.edit(pause.ref, in: &transaction) { $0.through = max(day, pause.from) } }
  }

  static func open<Source: RecordSource & ~Copyable>(in source: borrowing Source) throws(MemoirRecordError) -> [HeroPauseRecord] {
    do throws(StoreError) {
      return try HeroPauseRecord.listing(in: source).entries.map(\.record).filter { $0.through == nil }
    } catch {
      throw .store(error)
    }
  }

  private static func write(_ pause: HeroPauseRecord, in transaction: inout WriteTransaction) throws(MemoirRecordError) {
    let reading: MemoirReading<MemoirEntry<HeroPauseRecord>>
    do throws(StoreError) {
      reading = try HeroPauseRecord.read(pause.ref, in: transaction)
    } catch {
      throw .store(error)
    }
    switch reading {
    case .absent: _ = try pause.create(in: &transaction)
    case .readable: _ = try HeroPauseRecord.edit(pause.ref, in: &transaction) { $0.through = pause.through }
    case .unreadable(let reason): throw .unreadable(pause.ref, reason)
    }
  }
}
