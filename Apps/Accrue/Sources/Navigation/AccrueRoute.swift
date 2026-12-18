/// A place on a navigation stack: a destination's screen, or a detail screen an area pushes. Each area owns its route enum and the view that shows it,
/// so adding a detail screen never touches the shell.
enum AccrueRoute: Hashable {
  case destination(AccrueDestination)
  case money(MoneyRoute)
  case settings(SettingsRoute)

  var destination: AccrueDestination? {
    guard case .destination(let destination) = self else { return nil }
    return destination
  }
}
