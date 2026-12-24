import ShadowDesignSystem
import SwiftUI

/// What the sheet shows while something is being read or written.
struct ImportWaiting: View {
  let step: ImportStep?
  let isStopping: Bool

  var body: some View {
    let fraction = isStopping ? nil : step?.fraction
    ScrollView {
      VStack(spacing: Spacing.space4) {
        ShadowSymbolTile(systemImage: "square.and.arrow.down", size: .large)
        ImportWords.stage(step, isStopping: isStopping)
          .shadowFont(.body)
          .foregroundStyle(ShadowColor.textPrimary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        ZStack {
          if let fraction { ProgressView(value: fraction).progressViewStyle(.shadowLinear) } else { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: ImportMetrics.progressWidth, minHeight: Spacing.space5)
      }
      .padding(Spacing.space6)
      .frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(ImportWords.stage(step, isStopping: isStopping))
      .accessibilityValue(fraction.map { Text(verbatim: $0.formatted(.percent.precision(.fractionLength(0)))) } ?? Text(verbatim: ""))
      .accessibilityAddTraits(.updatesFrequently)
      .accessibilityIdentifier(ImportAccessibilityID.progress)
    }
    .defaultScrollAnchor(.center)
    .scrollBounceBehavior(.basedOnSize)
  }
}
