import ShadowStore

enum ReadSources {
  static func listing<Record: AccrueRecord>(_: Record.Type, in transaction: ReadTransaction) throws(StoreError) -> (records: [Record], unreadable: Int) {
    let listing = try Record.listing(in: transaction)
    return (listing.entries.filter { !$0.isRemoved }.map(\.record), listing.unreadable)
  }
}
