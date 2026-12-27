import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The title as large text of any number of lines. Return and the down arrow go on to the page, whose text hands the caret back when it leaves at the top.
struct PageTitleField: View {
  let model: PageModel
  let design: Font.Design
  let isEditable: Bool
  var style = ShadowTextStyle.largeTitle
  @FocusState.Binding var isFocused: Bool
  @State private var selection: SwiftUI.TextSelection?
  @State private var height: CGFloat = 0
  @State private var lineHeight: CGFloat = 0

  var body: some View {
    if isEditable { field } else { words }
  }

  private var words: some View {
    Text(verbatim: PageTitle.shown(model.title.text))
      .shadowFont(style)
      .fontWeight(.bold)
      .fontDesign(design)
      .foregroundStyle(ShadowColor.textPrimary)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier(PageAccessibilityID.title)
  }

  private var field: some View {
    TextField(text: text, selection: $selection, prompt: Text("Untitled", tableName: "Page").foregroundStyle(ShadowColor.textPlaceholder).shadowPrompt(), axis: .vertical) {
      Text("Page title", tableName: "Page")
    }
    .textFieldStyle(.plain)
    .shadowFont(style)
    .fontWeight(.bold)
    .fontDesign(design)
    .foregroundStyle(ShadowColor.textPrimary)
    .submitLabel(.next)
    .focused($isFocused)
    .onSubmit(enterText)
    .onKeyPress(.downArrow) {
      guard isAtLastLine else { return .ignored }
      enterText()
      return .handled
    }
    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { height = $0 })
    .background {
      Text(verbatim: "A").shadowFont(style).fontWeight(.bold).fontDesign(design).fixedSize().hidden().accessibilityHidden(true)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { lineHeight = $0 })
    }
    .onChange(of: isFocused) { _, isFocused in
      if isFocused { model.leaveText() } else { model.title.endEditing() }
    }
    .onChange(of: model.title.replacements) { selection = nil }
    .onChange(of: model.titleRequest, initial: true) { _, request in if let request { takeCaret(request) } }
    .accessibilityAddTraits(.isHeader)
    .accessibilityIdentifier(PageAccessibilityID.title)
  }

  /// A keyboard on glass types its Return into the text, where a title has no use for it.
  private var text: Binding<String> {
    Binding(
      get: { model.title.text },
      set: { new in
        switch TitleInput(new, from: model.title.text) {
        case .words(let words): model.title.type(words)
        case .leaves:
          model.title.refuse()
          enterText()
        }
      })
  }

  private var isAtLastLine: Bool {
    if height < lineHeight * 1.5 { return true }
    guard case .selection(let range)? = selection?.indices else { return false }
    return range.lowerBound >= model.title.text.endIndex
  }

  private func enterText() {
    guard model.canEnterText else {
      isFocused = false
      return
    }
    model.enterText()
  }

  private func takeCaret(_ request: PageModel.TitleRequest) {
    model.titleRequest = nil
    isFocused = true
    guard request == .end else { return }
    Task {
      // A Mac selects all of a field that takes the focus; coming from the text below, the caret belongs at the end.
      await Task.yield()
      selection = SwiftUI.TextSelection(insertionPoint: model.title.text.endIndex)
    }
  }
}
