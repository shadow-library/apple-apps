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
  @ScaledMetric(relativeTo: .largeTitle) private var markSide = ShadowMetrics.tapTarget * 2
  @ScaledMetric(relativeTo: .title2) private var symbolWidth = ShadowMetrics.tapTarget

  public init(mark: Image, title: Text, features: [ShadowWelcomeFeature], note: Text? = nil, identifier: String? = nil, @ViewBuilder actions: () -> Actions) {
    self.mark = mark
    self.title = title
    self.features = features
    self.note = note
    self.identifier = identifier
    self.actions = actions()
  }

  /// The actions stand below the scroll view, not in a safe-area inset, whose content the Mac's accessibility hit test does not find.
  public var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: Spacing.space8) {
          VStack(spacing: Spacing.space4) {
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
              .accessibilityAddTraits(.isHeader)
              .shadowIdentifier(identifier)
          }
          VStack(alignment: .leading, spacing: Spacing.space6) {
            ForEach(features) { feature in row(feature) }
          }
        }
        .padding(.horizontal, Spacing.space6)
        .padding(.top, Spacing.space10)
        .padding(.bottom, Spacing.space6)
        .frame(maxWidth: ShadowMetrics.readableWidth)
        .frame(maxWidth: .infinity)
      }
      .scrollBounceBehavior(.basedOnSize)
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
    }
    .background(ShadowColor.surfaceApp)
  }

  private func row(_ feature: ShadowWelcomeFeature) -> some View {
    HStack(alignment: .top, spacing: Spacing.space4) {
      Image(systemName: feature.systemImage)
        .shadowFont(.title2)
        .foregroundStyle(ShadowColor.accentText)
        .frame(width: symbolWidth)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.space1) {
        feature.title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        feature.message.shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }
}
