import ShadowDesignSystem
import SwiftUI

struct FootnoteSheet: View {
  let footnote: FootnoteReference
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Text(verbatim: footnote.text)
      .shadowFont(.body)
      .foregroundStyle(ShadowColor.textPrimary)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, Spacing.space4)
      .accessibilityIdentifier(ReaderAccessibilityID.footnoteText)
      .shadowSheetGutter()
      .shadowFittedDetents()
      .shadowSheetHeader(
        Text("Note \(footnote.number)", tableName: "Reader"), contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Close", tableName: "Reader"), identifier: ReaderAccessibilityID.footnoteClose) { dismiss() }
      )
      #if os(macOS)
        .frame(minWidth: 360, minHeight: 160)
      #endif
  }
}
