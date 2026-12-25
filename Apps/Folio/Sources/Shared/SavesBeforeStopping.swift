import Foundation
import ShadowAppShell
import SwiftUI

/// A field that saves when it is left hears nothing of that when the app stops or is suspended while it has the keyboard. This saves what it holds then. The field stays
/// open, since the app may go on: `save` must not end the editing.
private struct SavesBeforeStopping: ViewModifier {
  let save: @MainActor () -> Void
  @State private var latest = Latest()

  func body(content: Content) -> some View {
    latest.save = save
    return
      content
      .onAppear {
        guard latest.token == nil else { return }
        latest.token = UnsavedWork.shared.register { [latest] in latest.save() }
      }
      .onDisappear {
        if let token = latest.token { UnsavedWork.shared.unregister(token) }
        latest.token = nil
      }
  }

  @MainActor
  private final class Latest {
    var save: @MainActor () -> Void = {}
    var token: UUID?
  }
}

extension View {
  func savesBeforeStopping(_ save: @escaping @MainActor () -> Void) -> some View { modifier(SavesBeforeStopping(save: save)) }
}
