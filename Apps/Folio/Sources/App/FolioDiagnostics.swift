import FolioCore
import ShadowAppShell

extension DiagnosticsSources {
  static func folio(_ services: FolioServices) -> DiagnosticsSources {
    let workspace = services.workspace
    return DiagnosticsSources(sync: services.sync, primary: workspace.store) { await FolioDiagnostics.summary(of: workspace) }
  }
}

/// Folio's part of a diagnostics report: how much of each kind the workspace holds, never what any of it says.
nonisolated enum FolioDiagnostics {
  static func summary(of workspace: FolioWorkspace) async -> [String: DiagnosticsValue] {
    do {
      let statistics = try await workspace.read { try WorkspaceStatistics.load(in: $0) }
      return [
        "pages": .count(statistics.pages), "databases": .count(statistics.databases), "rows": .count(statistics.rows), "blocks": .count(statistics.blocks),
        "tags": .count(statistics.tags), "attachments": .count(statistics.attachments),
      ]
    } catch {
      return ["workspace": .code(error.code)]
    }
  }
}
