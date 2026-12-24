import SwiftUI

public struct ShadowWelcomeFeature: Identifiable {
  public let id: String
  let systemImage: String
  let title: Text
  let message: Text

  public init(id: String, systemImage: String, title: Text, message: Text) {
    self.id = id
    self.systemImage = systemImage
    self.title = title
    self.message = message
  }
}

/// A first-run page: the app's mark and name, what the app does in a few rows, a closing note, and the actions held at the bottom of the screen.
public struct ShadowWelcome<Actions: View>: View {
  /// Apple's app-icon corner, as a share of the icon's side.
  static var markCornerRatio: CGFloat { 0.225 }

  private let mark: Image
  private let title: Text
  private let features: [ShadowWelcomeFeature]
  private let note: Text?
  private let identifier: String?
  private let actions: Actions
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var pageHeight: CGFloat = 0
  @State private var footerHeight: CGFloat = 0
  @ScaledMetric(relativeTo: .largeTitle) private var fullMarkSide = ShadowMetrics.tapTarget * 2
  @ScaledMetric(relativeTo: .largeTitle) private var shortMarkSide = ShadowMetrics.tapTarget
  @ScaledMetric(relativeTo: .title2) private var symbolWidth = ShadowMetrics.tapTarget

  public init(mark: Image, title: Text, features: [ShadowWelcomeFeature], note: Text? = nil, identifier: String? = nil, @ViewBuilder actions: () -> Actions) {
    self.mark = mark
    self.title = title
    self.features = features
    self.note = note
    self.identifier = identifier
    self.actions = actions()
  }

  /// Pinned actions stand below the scroll view, not in a safe-area inset, whose content the Mac's accessibility hit test does not find.
  public var body: some View {
    let isShort = ShadowWelcomeLayout.isShort(pageHeight: pageHeight)
    let pinsActions = ShadowWelcomeLayout.pinsActions(isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, footerHeight: footerHeight, pageHeight: pageHeight)
    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 0) {
          VStack(spacing: isShort ? Spacing.space4 : Spacing.space8) {
            header(isShort: isShort)
            VStack(alignment: .leading, spacing: isShort ? Spacing.space4 : Spacing.space6) {
              ForEach(features) { feature in row(feature) }
            }
          }
          .padding(.horizontal, Spacing.space6)
          .padding(.top, isShort ? Spacing.space4 : Spacing.space10)
          .padding(.bottom, Spacing.space6)
          .frame(maxWidth: ShadowMetrics.readableWidth)
          .frame(maxWidth: .infinity)
          if !pinsActions { footer }
        }
      }
      .scrollBounceBehavior(.basedOnSize)
      .scrollIndicatorsFlash(onAppear: true)
      if pinsActions { footer }
    }
    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { pageHeight = $0 })
    .background(ShadowColor.surfaceApp)
  }

  private func header(isShort: Bool) -> some View {
    let markSide = isShort ? shortMarkSide : fullMarkSide
    return VStack(spacing: isShort ? Spacing.space2 : Spacing.space4) {
      mark
        .resizable()
        .interpolation(.high)
        .aspectRatio(contentMode: .fit)
        .frame(width: markSide, height: markSide)
        .clipShape(RoundedRectangle(cornerRadius: markSide * Self.markCornerRatio, style: .continuous))
        .accessibilityHidden(true)
      title
        .shadowFont(.largeTitle)
        .foregroundStyle(ShadowColor.textPrimary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .shadowIdentifier(identifier)
    }
  }

  private var footer: some View {
    VStack(spacing: Spacing.space3) {
      if let note {
        note
          .shadowFont(.footnote)
          .foregroundStyle(ShadowColor.textSecondary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: Spacing.space3) {
        actions
      }
      .controlSize(.large)
      .shadowActionWidth()
    }
    .padding(.horizontal, Spacing.space6)
    .padding(.vertical, Spacing.space4)
    .frame(maxWidth: ShadowMetrics.readableWidth)
    .frame(maxWidth: .infinity)
    .fixedSize(horizontal: false, vertical: true)
    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { footerHeight = $0 })
  }

  private func row(_ feature: ShadowWelcomeFeature) -> some View {
    let isStacked = dynamicTypeSize.isAccessibilitySize
    let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.space2)) : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.space4))
    return layout {
      Image(systemName: feature.systemImage)
        .shadowFont(.title2)
        .foregroundStyle(ShadowColor.accentText)
        .frame(width: isStacked ? nil : symbolWidth)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        feature.title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        feature.message.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .accessibilityElement(children: .combine)
  }
}

nonisolated enum ShadowWelcomeLayout {
  private static let shortPageHeight: CGFloat = 700
  private static let largestPinnedShare: CGFloat = 0.5

  static func isShort(pageHeight: CGFloat) -> Bool { pageHeight > 0 && pageHeight < shortPageHeight }

  static func pinsActions(isAccessibilitySize: Bool, footerHeight: CGFloat, pageHeight: CGFloat) -> Bool {
    guard !isAccessibilitySize else { return false }
    return pageHeight == 0 || footerHeight <= pageHeight * largestPinnedShare
  }
}
