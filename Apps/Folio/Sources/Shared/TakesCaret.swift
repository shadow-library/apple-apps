import SwiftUI

extension View {
  /// For a field that comes into a window which is already open. Asked for as the field appears, a Mac gives the caret to the first field of the window instead, and the
  /// owner types into the title of the page.
  func takesCaret(_ isFocused: FocusState<Bool>.Binding) -> some View {
    task {
      try? await Task.sleep(for: .milliseconds(20))
      if !Task.isCancelled { isFocused.wrappedValue = true }
    }
  }
}
