/// The texts whose words the system is still composing. Nothing but their views knows those words, not even that there are any.
@MainActor
final class Compositions {
  static let shared = Compositions()

  private struct Open {
    weak var controller: BlockTextController?
  }

  private var open: [ObjectIdentifier: Open] = [:]

  func begin(_ controller: BlockTextController) { open[ObjectIdentifier(controller)] = Open(controller: controller) }
  func end(_ controller: BlockTextController) { open[ObjectIdentifier(controller)] = nil }

  /// Takes the words as they are. It is asked before the app stops, so that they are unsaved work like all others, and for the texts of one window before that goes.
  func endAll(where isMeant: (any BlockTextSurface) -> Bool = { _ in true }) {
    for controller in open.values.compactMap(\.controller) {
      if let surface = controller.surface, isMeant(surface) { controller.endComposing() }
    }
  }
}
