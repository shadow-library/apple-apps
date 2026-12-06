import ShadowDesignSystem
import SwiftUI

struct ZoomedImageSheet: View {
  static let scales: ClosedRange<CGFloat> = 1...6
  static let doubleTapScale: CGFloat = 2.5

  let zoomed: ZoomedImage
  @State private var scale: CGFloat = 1
  @State private var settledScale: CGFloat = 1
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { geometry in
      ScrollView([.horizontal, .vertical]) {
        picture
          .resizable()
          .scaledToFit()
          .frame(width: geometry.size.width * scale, height: geometry.size.height * scale)
          .accessibilityLabel(Text(verbatim: zoomed.label))
          .accessibilityIdentifier(ReaderAccessibilityID.zoomImage)
      }
      .scrollIndicators(scale > 1 ? .automatic : .hidden)
      .gesture(
        MagnifyGesture()
          .onChanged { value in scale = Self.clamp(settledScale * value.magnification) }
          .onEnded { _ in settledScale = scale }
      )
      .onTapGesture(count: 2) {
        withAnimation(reduceMotion ? nil : .smooth) { scale = scale > 1 ? 1 : Self.doubleTapScale }
        settledScale = scale
      }
    }
    .shadowSheetHeader(
      Text("Illustration", tableName: "Reader"), contentInsets: .none,
      cancel: ShadowSheetCancel(Text("Close", tableName: "Reader"), identifier: ReaderAccessibilityID.zoomCancel) { dismiss() },
      confirm: ShadowSheetConfirm(Text("Done", tableName: "Reader"), identifier: ReaderAccessibilityID.zoomDone) { dismiss() }
    )
    .presentationDetents([.large])
    #if os(macOS)
      .frame(minWidth: 520, minHeight: 480)
    #endif
  }

  private var picture: Image {
    #if canImport(UIKit)
      Image(uiImage: zoomed.image)
    #else
      Image(nsImage: zoomed.image)
    #endif
  }

  private static func clamp(_ value: CGFloat) -> CGFloat {
    min(max(value, scales.lowerBound), scales.upperBound)
  }
}
