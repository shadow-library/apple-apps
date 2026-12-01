import SwiftUI

public struct ShadowPasswordField: View {
  private let label: Text
  private let prompt: Text?
  private let showLabel: Text
  private let hideLabel: Text
  private let identifier: String?
  private let revealIdentifier: String?
  @Binding private var text: String
  @State private var isRevealed = false
  @FocusState private var ownFocus: Bool
  private let externalFocus: FocusState<Bool>.Binding?

  public init(_ title: LocalizedStringKey, text: Binding<String>, showLabel: LocalizedStringKey, hideLabel: LocalizedStringKey, focus: FocusState<Bool>.Binding? = nil) {
    self.init(text: text, label: Text(title), showLabel: Text(showLabel), hideLabel: Text(hideLabel), focus: focus)
  }

  public init(
    text: Binding<String>, label: Text, prompt: Text? = nil, showLabel: Text, hideLabel: Text, identifier: String? = nil, revealIdentifier: String? = nil,
    focus: FocusState<Bool>.Binding? = nil
  ) {
    self.label = label
    self.prompt = prompt
    self.showLabel = showLabel
    self.hideLabel = hideLabel
    self.identifier = identifier
    self.revealIdentifier = revealIdentifier
    _text = text
    externalFocus = focus
  }

  public var body: some View {
    field
      .focused(focus)
      .textContentType(.password)
      .autocorrectionDisabled()
      #if !os(macOS)
        .textInputAutocapitalization(.never)
      #endif
      .shadowField(
        isFocused: focus.wrappedValue, identifier: identifier,
        trailing: {
          Button(action: toggleReveal) {
            Image(systemName: isRevealed ? "eye.slash" : "eye")
              .frame(minWidth: Spacing.space6, minHeight: Spacing.space6)
              .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(isRevealed ? hideLabel : showLabel)
          .shadowIdentifier(revealIdentifier)
        })
  }

  private var focus: FocusState<Bool>.Binding { externalFocus ?? $ownFocus }

  @ViewBuilder
  private var field: some View {
    if isRevealed {
      TextField(text: $text, prompt: prompt) { label }
    } else {
      SecureField(text: $text, prompt: prompt) { label }
    }
  }

  private func toggleReveal() {
    let wasFocused = focus.wrappedValue
    isRevealed.toggle()
    guard wasFocused else { return }
    Task { focus.wrappedValue = true }
  }
}
