import Combine
import SwiftUI

#if os(macOS)
  import AppKit
#elseif canImport(UIKit)
  import UIKit
#endif

/// UIKit empties a secure field at the first key after it regains focus, and AppKit selects the whole text, so typing after Show or Hide would replace what was there.
struct ShadowPasswordCaret: ViewModifier {
  @Binding var isPending: Bool

  #if os(macOS)
    func body(content: Content) -> some View {
      content.onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { notification in
        guard isPending, let editor = notification.object as? NSTextView, editor.isFieldEditor else { return }
        let end = editor.string.utf16.count
        guard end > 0, editor.selectedRange() == NSRange(location: 0, length: end) else { return }
        isPending = false
        editor.setSelectedRange(NSRange(location: end, length: 0))
      }
    }
  #else
    func body(content: Content) -> some View {
      content.onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
        guard isPending, let field = notification.object as? UITextField, field.isSecureTextEntry, let text = field.text, !text.isEmpty else { return }
        isPending = false
        field.text = nil
        field.insertText(text)
      }
    }
  #endif
}
