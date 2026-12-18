import Foundation
import ShadowAppShell

typealias AccrueVaultModel = VaultModel<AccrueOpenedVault>

extension VaultModel where Opened == AccrueOpenedVault {
  static func live() -> AccrueVaultModel {
    #if DEBUG
      live(in: AccrueUITestMode.current)
    #else
      AccrueVaultModel { wallClock throws(VaultOpenError) in
        do throws(AccrueVaultOpenError) {
          return try await AccrueVaultOpener.open(try AccrueVaultOpener.appLocation(), clock: AccrueClock(now: wallClock))
        } catch {
          throw error.vaultOpenError
        }
      }
    #endif
  }
}
