import Foundation
import Observation
import ShadowAppShell

/// A name or a summary as it is typed: written after a pause, once the field is left, and before the app stops. A field that has gone still writes what was typed.
@MainActor
@Observable
final class SavedText {
  private var edited: EditedText
  @ObservationIgnored private let write: @MainActor (String) async throws -> Void
  @ObservationIgnored private let fail: @MainActor (any Error) -> Void
  @ObservationIgnored private let unsaved: UnsavedWork
  @ObservationIgnored private let pause: Duration
  @ObservationIgnored private var token: UUID?
  @ObservationIgnored private var timer: Task<Void, Never>?
  @ObservationIgnored private var saving: Task<Void, Never>?

  init(
    _ stored: String, unsaved: UnsavedWork = .shared, pause: Duration = .milliseconds(700), write: @escaping @MainActor (String) async throws -> Void,
    fail: @escaping @MainActor (any Error) -> Void
  ) {
    edited = EditedText(stored)
    self.unsaved = unsaved
    self.pause = pause
    self.write = write
    self.fail = fail
  }

  var text: String {
    get { edited.text }
    set {
      guard newValue != edited.text else { return }
      edited.text = newValue
      if token == nil { token = unsaved.register { await self.save() } }
      timer?.cancel()
      timer = Task {
        if (try? await Task.sleep(for: pause)) != nil { await save() }
      }
    }
  }

  /// What the store holds now.
  func hear(_ stored: String) { edited.receive(stored) }

  /// Returns once what was typed is stored, or could not be.
  func save() async {
    let earlier = saving
    let next = Task {
      await earlier?.value
      guard let text = edited.take() else { return }
      do {
        try await write(text)
      } catch {
        fail(error)
      }
    }
    saving = next
    await next.value
    guard !edited.isChanged, let token else { return }
    unsaved.unregister(token)
    self.token = nil
  }
}
