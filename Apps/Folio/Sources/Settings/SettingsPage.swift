import Foundation

/// The pages of the settings. The raw values are part of a window's saved place.
nonisolated enum SettingsPage: String, CaseIterable {
  case general, sync, data, backups, recovery, schedule, delete, about

  /// Those the settings list; the others open from one of these.
  static let listed: [Self] = [.general, .sync, .data, .recovery, .schedule, .about]

  var title: LocalizedStringResource {
    switch self {
    case .general: LocalizedStringResource("General", table: "Settings")
    case .sync: LocalizedStringResource("Storage & Sync", table: "Settings")
    case .data: LocalizedStringResource("Your Data", table: "Settings")
    case .backups: LocalizedStringResource("Backups", table: "Settings")
    case .recovery: LocalizedStringResource("Data Recovery", table: "Settings")
    case .schedule: LocalizedStringResource("Repeating Templates", table: "Settings")
    case .delete: LocalizedStringResource("Delete Workspace", table: "Settings")
    case .about: LocalizedStringResource("About Shadow Folio", table: "Settings")
    }
  }

  var systemImage: String {
    switch self {
    case .general: "gearshape"
    case .sync: "arrow.triangle.2.circlepath"
    case .data: "externaldrive"
    case .backups: "clock.arrow.circlepath"
    case .recovery: "cross.case"
    case .schedule: "repeat"
    case .delete: "trash"
    case .about: "info.circle"
    }
  }
}
