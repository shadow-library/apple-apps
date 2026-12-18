import AccrueCore
import ShadowAppShell

extension DiagnosticsSources {
  static func accrue(_ opened: AccrueOpenedVault?, sync: SyncRuntimes, ai: AIServices) -> DiagnosticsSources {
    let isDemo = ai.isDemo
    return DiagnosticsSources(sync: sync, ai: ai, primary: opened?.store) { await AccrueDiagnostics.summary(isDemo: isDemo) }
  }
}

enum AccrueDiagnostics {
  static func summary(isDemo: Bool, reminders: ReminderDeviceSetting = ReminderDeviceSetting()) -> [String: DiagnosticsValue] {
    var summary: [String: DiagnosticsValue] = ["schemaVersion": .count(AccrueSchema.version)]
    if !isDemo { summary["remindsOnThisDevice"] = .flag(reminders.isOn) }
    return summary
  }
}
