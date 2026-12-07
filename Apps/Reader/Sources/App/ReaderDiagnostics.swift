import Foundation
import ReaderCore
import ShadowAppShell
import ShadowStore

extension DiagnosticsSources {
  static func reader(stores: ReaderStores, sync: SyncRuntimes, syncs: Bool) -> DiagnosticsSources {
    DiagnosticsSources(sync: sync, primary: stores.main, stores: ["content": stores.content]) { await ReaderDiagnostics.summary(of: stores, syncs: syncs) }
  }
}

/// Reader's part of a diagnostics report: how many novels, sources and downloaded novels the library holds, and whether this device chose to sync it.
nonisolated enum ReaderDiagnostics {
  static func summary(of stores: ReaderStores, syncs: Bool) async -> [String: DiagnosticsValue] {
    var summary: [String: DiagnosticsValue] = ["syncChosen": .flag(syncs)]
    do {
      let counts = try await stores.main.read { transaction in
        (
          works: try WorkRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.count,
          sources: try SourceRecord.listing(in: transaction).entries.filter { !$0.isRemoved }.count
        )
      }
      summary["works"] = .count(counts.works)
      summary["sources"] = .count(counts.sources)
    } catch {
      summary["works"] = .code(error.code)
    }
    do {
      summary["downloaded"] = .count(try await stores.content.read(ContentStorePresence.novels).count)
    } catch {
      summary["downloaded"] = .code(error.code)
    }
    return summary
  }
}
