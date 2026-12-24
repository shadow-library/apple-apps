/// The texts whose words the system is still composing. Nothing but their views knows those words, not even that there are any.
@MainActor
final class Compositions {
  static let shared = Compositions()

  private var open: [ObjectIdentifier: () -> Void] = [:]

  func begin(_ controller: BlockTextController) { open[ObjectIdentifier(controller)] = { [weak controller] in controller?.endComposing() } }
  func end(_ controller: BlockTextController) { open[ObjectIdentifier(controller)] = nil }

  /// Takes the words as they are. It is asked before the app stops, so that they are unsaved work like all others.
  func endAll() { for end in Array(open.values) { end() } }
}
