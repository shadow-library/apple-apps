import SwiftUI

// An alert's buttons take the tint around the view that asks: no accent reads on its glass, and any tint keeps the appearance the alert opened in.
extension View {
  public func shadowAlert(_ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: () -> some View) -> some View {
    shadowAsking { $0.alert(title, isPresented: isPresented, actions: actions) }
  }

  public func shadowAlert(_ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: () -> some View, @ViewBuilder message: () -> some View) -> some View {
    shadowAsking { $0.alert(title, isPresented: isPresented, actions: actions, message: message) }
  }

  public func shadowAlert<Value>(_ title: Text, isPresented: Binding<Bool>, presenting value: Value?, @ViewBuilder actions: (Value) -> some View) -> some View {
    shadowAsking { $0.alert(title, isPresented: isPresented, presenting: value, actions: actions) }
  }

  public func shadowAlert<Value>(
    _ title: Text, isPresented: Binding<Bool>, presenting value: Value?, @ViewBuilder actions: (Value) -> some View, @ViewBuilder message: (Value) -> some View
  ) -> some View {
    shadowAsking { $0.alert(title, isPresented: isPresented, presenting: value, actions: actions, message: message) }
  }

  public func shadowConfirmationDialog(
    _ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> some View,
    @ViewBuilder message: () -> some View
  ) -> some View {
    shadowAsking { $0.confirmationDialog(title, isPresented: isPresented, titleVisibility: titleVisibility, actions: actions, message: message) }
  }

  private func shadowAsking(_ ask: (ShadowAskingContent<Self>) -> some View) -> some View {
    #if os(iOS)
      ask(ShadowAskingContent(content: self)).tint(Color?.none)
    #else
      ask(ShadowAskingContent(content: self))
    #endif
  }
}

private struct ShadowAskingContent<Content: View>: View {
  let content: Content

  var body: some View {
    #if os(iOS)
      content.tint(ShadowTheme.tint.color)
    #else
      content
    #endif
  }
}
