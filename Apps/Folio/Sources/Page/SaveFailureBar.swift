import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Says that what was typed is not saved, and stays until it is. Nothing is shown while saving works.
struct SaveFailureBar: View {
  let model: PageModel
  let editor: PageEditorModel
  @State private var failure: PresentedError?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    ZStack {
      if let failure { bar(failure).shadowTransition(.opacity) }
    }
    .shadowAnimation(.normal, value: failure)
    .onChange(of: editor.saveState, initial: true) { _, state in
      switch state {
      case .saved: failure = nil
      // Trying again is not yet a success.
      case .saving: break
      case .failed(let error): failure = error
      }
    }
  }

  private func bar(_ failure: PresentedError) -> some View {
    let isStacked = sizeClass == .compact || typeSize.isAccessibilitySize
    let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space2)) : AnyLayout(HStackLayout(spacing: Spacing.space3))
    return layout {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.space2) {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(ShadowColor.warningText).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text("Your last changes are not saved", tableName: "Page").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
          Text(verbatim: failure.headline).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      HStack(spacing: Spacing.space2) {
        Button {
          editor.saveNow()
        } label: {
          Text("Try Again", tableName: "Page")
        }
        .disabled(editor.saveState == .saving)
        .accessibilityIdentifier(PageAccessibilityID.saveTryAgain)
        Button {
          model.copyPage()
        } label: {
          Text("Copy Page", tableName: "Page")
        }
        .accessibilityIdentifier(PageAccessibilityID.saveCopyPage)
      }
      .buttonStyle(.shadowBordered)
      .controlSize(.small)
    }
    .padding(Spacing.space3)
    .frame(maxWidth: Self.width)
    .shadowGlass(.regular, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
    .padding(.horizontal, Spacing.space4)
    .padding(.vertical, Spacing.space2)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(PageAccessibilityID.saveFailure)
  }

  private static let width: CGFloat = 680
}
