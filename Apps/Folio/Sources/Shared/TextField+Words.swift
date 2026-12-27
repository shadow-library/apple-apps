import ShadowDesignSystem
import SwiftUI

extension TextField where Label == Text {
  /// A field that says what it is for while it is empty, in a color that can be read: the system draws a label that stands in for a prompt too pale. In a `Form` the Mac shows the
  /// label beside the field, so that `inForm` leaves the prompt to iOS.
  init(_ words: Text, text: Binding<String>, axis: Axis = .horizontal, inForm: Bool = false) {
    #if os(macOS)
      let prompt = inForm ? nil : words.shadowPrompt()
    #else
      let prompt = words.shadowPrompt()
    #endif
    self.init(text: text, prompt: prompt, axis: axis) { words }
  }
}
