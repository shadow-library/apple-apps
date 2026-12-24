import FolioCore
import Observation

/// The day weeks start on: the one the owner chose for the workspace, or the device's.
@MainActor
@Observable
final class LayoutWeek {
  private(set) var start = DeviceWeek.start

  func observe(_ workspace: FolioWorkspace) async {
    do {
      for try await chosen in workspace.observe([.settings], { try $0.settings().weekStart }) { start = chosen ?? DeviceWeek.start }
    } catch {
      // The device's own first day is a good answer too.
      return
    }
  }
}
