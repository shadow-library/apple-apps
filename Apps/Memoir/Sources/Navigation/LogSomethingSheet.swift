import ShadowDesignSystem
import SwiftUI

struct LogSomethingButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title: { Text("Log", tableName: "Navigation") }, icon: { Image(systemName: "square.and.pencil") })
    }
    .accessibilityIdentifier(NavigationAccessibilityID.toolbarLog)
  }
}

extension View {
  /// The chosen form opens once the sheet is gone, since a sheet the choice presents (a meal's) cannot open while this one is still dismissing.
  func logSomethingSheet(isPresented: Binding<Bool>, navigator: MemoirNavigator) -> some View {
    modifier(LogSomethingPresenter(isPresented: isPresented, navigator: navigator))
  }
}

private struct LogSomethingPresenter: ViewModifier {
  @Binding var isPresented: Bool
  let navigator: MemoirNavigator
  @State private var chosen: MemoirLogChoice?

  func body(content: Content) -> some View {
    content.sheet(isPresented: $isPresented, onDismiss: openChosen) {
      LogSomethingSheet(choices: navigator.map.logChoices) { choice in
        chosen = choice
        isPresented = false
      }
    }
  }

  private func openChosen() {
    guard let choice = chosen else { return }
    chosen = nil
    navigator.log(choice)
  }
}

private struct LogSomethingSheet: View {
  let choices: [MemoirLogChoice]
  let choose: (MemoirLogChoice) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      ForEach(choices) { choice in
        Button {
          choose(choice)
        } label: {
          HStack(spacing: Spacing.space3) {
            ShadowSymbolTile(systemImage: choice.systemImage)
            Text(choice.title).shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(Spacing.space3)
        }
        .buttonStyle(.shadowCard)
        .accessibilityIdentifier(NavigationAccessibilityID.logSheetChoice(choice.rawValue))
      }
    }
    .padding(Spacing.space4)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(NavigationAccessibilityID.logSheet)
    .shadowFittedDetents()
    .shadowSheetHeader(
      Text("Log Something", tableName: "Navigation"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Cancel", tableName: "Navigation"), identifier: NavigationAccessibilityID.logSheetCancel) { dismiss() })
  }
}
