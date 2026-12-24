import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Something a page of the settings could not read, with a way to try again.
struct SettingsFailure: View {
  let failure: PresentedError
  let identifier: String
  let retryIdentifier: String
  let retry: () -> Void

  var body: some View {
    ShadowCallout(Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: identifier) {
      Button(action: retry) { Text("Try Again", tableName: "Settings") }
        .accessibilityIdentifier(retryIdentifier)
    }
  }
}
