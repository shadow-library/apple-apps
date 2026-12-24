import FolioCore
import Foundation
import ShadowAppShell

@testable import Folio

@MainActor
enum LibraryServices {
  /// Services that reach neither the owner's defaults nor sync. Nothing is started.
  static func make(_ workspace: FolioWorkspace, defaults: UserDefaults) -> FolioServices {
    FolioServices(workspace: workspace, sync: SyncRuntimes(identity: .folio, factory: nil), defaults: defaults)
  }
}
