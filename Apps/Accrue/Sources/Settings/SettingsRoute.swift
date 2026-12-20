import ShadowAppShell
import SwiftUI

enum SettingsRoute: Hashable {
  case timeZone
  case importExpenses
  case export
  case deleteVault
  case about
}

struct SettingsRouteView: View {
  let route: SettingsRoute
  let context: AccrueScreenContext

  var body: some View {
    switch route {
    case .timeZone: SettingsTimeZoneView(context: context)
    case .importExpenses: ExpenseImportView(context: context)
    case .export: ExportView(context: context)
    case .deleteVault: DeleteVaultView(context: context)
    case .about: AboutView(identity: .accrue, disclosures: AboutDisclosure.accrue)
    }
  }
}
