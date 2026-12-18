import SwiftUI

struct AccrueRouteView: View {
  let route: AccrueRoute
  let context: AccrueScreenContext

  var body: some View {
    switch route {
    case .destination(let destination): AccrueDestinationView(destination: destination, context: context)
    case .money(let route): MoneyRouteView(route: route, context: context)
    case .settings(let route): SettingsRouteView(route: route, context: context)
    }
  }
}
