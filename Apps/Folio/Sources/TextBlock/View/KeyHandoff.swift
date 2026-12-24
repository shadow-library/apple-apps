import Foundation

/// Keys pressed between a key that moves the caret to another block and the moment that block has it. They belong there, so they wait. A fast typist and a test get
/// ahead of the screen this way without a letter landing in the line above.
@MainActor
final class KeyHandoff {
  static let shared = KeyHandoff()

  enum Key: Equatable {
    case words(String)
    case enter
    case backspace
    case tab(backward: Bool)
  }

  /// Longer than any screen update takes; what still waits then goes to where it was typed.
  static let patience = Duration.milliseconds(250)

  private(set) var waiting: [Key] = []
  private weak var owner: BlockTextController?
  private var isOpen = false
  private var deadline: Task<Void, Never>?

  /// Keys typed into this text wait from now on.
  func begin(_ controller: BlockTextController, for patience: Duration = patience) {
    owner = controller
    isOpen = true
    deadline?.cancel()
    deadline = Task { [weak self] in
      try? await Task.sleep(for: patience)
      guard let self, !Task.isCancelled, isOpen else { return }
      // Without the text they were typed into there is nowhere to put them, least of all into whatever comes next.
      if let owner { finish(owner) } else { drop() }
    }
  }

  /// Keeps a key back. False when nothing is being handed over, and the key is the view's own.
  func hold(_ key: Key, from controller: BlockTextController) -> Bool {
    guard isOpen, owner === controller else { return false }
    waiting.append(key)
    return true
  }

  /// The caret has arrived. A key that sends it on keeps the rest waiting.
  func finish(_ controller: BlockTextController) {
    deadline?.cancel()
    isOpen = false
    while !isOpen, !waiting.isEmpty { controller.replay(waiting.removeFirst()) }
  }

  private func drop() {
    isOpen = false
    waiting = []
  }

  func isHolding(for controller: BlockTextController) -> Bool { isOpen && owner === controller }
}
