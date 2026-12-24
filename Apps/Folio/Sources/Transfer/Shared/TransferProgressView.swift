import ShadowDesignSystem
import SwiftUI

/// What is being done and how far it is, with a button to stop it where the screen has no other.
struct TransferProgressView: View {
  /// In a sheet of its own.
  static let width: CGFloat = 420

  let title: Text
  let step: TransferStep?
  /// It was asked to stop and is putting things back.
  var isStopping = false
  let identifier: String
  var cancel: (() -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        ProgressView(value: isStopping ? nil : step?.fraction).progressViewStyle(.shadowMeter)
        detail.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(identifier)
      if let cancel {
        Button(role: .cancel, action: cancel) { Text("Cancel", tableName: "Transfer") }
          .buttonStyle(.shadowBordered)
          .disabled(isStopping)
          .accessibilityIdentifier(TransferAccessibilityID.progressCancel)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var detail: Text {
    if isStopping { return Text("Stopping", tableName: "Transfer") }
    guard let step else { return Text("Getting ready", tableName: "Transfer") }
    return Text(step.title)
  }
}

#Preview {
  VStack(spacing: Spacing.space6) {
    TransferProgressView(title: Text(verbatim: "Restoring"), step: TransferStep(title: "Writing pages", fraction: 0.4), identifier: "a")
    TransferProgressView(title: Text(verbatim: "Restoring"), step: nil, isStopping: true, identifier: "b") {}
  }
  .padding(Spacing.space5)
  .shadowTheme()
}
