import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// In the place of a screen or a list that could not be read.
struct LibraryFailure: View {
  let failure: PresentedError
  let identifier: String
  let retry: () -> Void

  var body: some View {
    ShadowContentUnavailable(Text(verbatim: failure.headline), kind: .error, message: failure.detail.map { Text(verbatim: $0) }) {
      Button(action: retry) { Text("Try Again", tableName: "Workspace") }.accessibilityIdentifier(identifier)
    }
  }
}

/// Above a list that still shows what it read before.
struct LibraryFailureRow: View {
  let failure: PresentedError
  let identifier: String
  let retry: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Label(title: { Text(verbatim: failure.headline) }, icon: { Image(systemName: "exclamationmark.triangle") }).shadowFont(.footnote)
      Button(action: retry) { Text("Try Again", tableName: "Workspace") }.buttonStyle(.shadowBordered).accessibilityIdentifier(identifier)
    }
    .padding(.vertical, Spacing.space1)
    .selectionDisabled()
  }
}
