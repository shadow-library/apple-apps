import SwiftUI

public struct ShadowLoading: View {
  nonisolated public enum Extent: Hashable, Sendable {
    case fill
    case section
    case inline
  }

  private let label: Text
  private let extent: Extent

  @ScaledMetric(relativeTo: .body) private var sectionHeight = ShadowLoadingMetrics.sectionHeight

  public init(_ label: Text, extent: Extent = .fill) {
    self.label = label
    self.extent = extent
  }

  public var body: some View {
    ProgressView { label }
      .labelsHidden()
      .accessibilityLabel(label)
      .frame(maxWidth: .infinity, minHeight: extent == .section ? sectionHeight : nil, maxHeight: extent == .fill ? .infinity : nil)
  }
}

nonisolated enum ShadowLoadingMetrics {
  static let sectionHeight = Spacing.space10 * 4
}
