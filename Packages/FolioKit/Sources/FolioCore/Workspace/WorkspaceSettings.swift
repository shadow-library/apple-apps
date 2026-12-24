import Foundation
import ShadowStore

/// Reads and changes the workspace's own settings, which every device shares.
public struct WorkspaceSettings: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  public func current() async throws(FolioError) -> SettingsRecord { try await workspace.read { try $0.settings() } }

  public func observe() -> AsyncThrowingStream<SettingsRecord, any Error> { workspace.observe([.settings]) { try $0.settings() } }

  /// Writes only what the closure changed. A name becomes one line without spaces around it, and a week start or a number of days that does not exist is put right.
  @discardableResult
  public func update(_ change: @Sendable (inout SettingsRecord) -> Void) async throws(FolioError) -> SettingsRecord {
    try await workspace.write { _, transaction in
      var settings = try SettingsRecord.read(.settings, in: transaction).entry?.record ?? SettingsRecord()
      change(&settings)
      let settled = SettingsRecord(
        name: PageTitle.oneLine(settings.name).trimmingCharacters(in: .whitespaces), icon: settings.icon, weekStart: settings.weekStart, trashDays: settings.trashDays,
        starterAdded: settings.starterAdded, quickNoteTemplate: settings.quickNoteTemplate)
      try settled.save(in: &transaction)
      return settled
    }
  }
}
