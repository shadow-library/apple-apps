import SwiftUI

nonisolated public enum ShadowSidebarBadge: Hashable, Sendable {
  case count(Int)
  case alert(Int)

  var count: Int? {
    guard case .count(let value) = self, value > 0 else { return nil }
    return value
  }

  var alertCount: Int? {
    guard case .alert(let value) = self, value > 0 else { return nil }
    return value
  }
}

public struct ShadowSidebarLabel: View {
  private let title: Text
  private let systemImage: String
  private let badge: ShadowSidebarBadge?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(_ title: Text, systemImage: String, badge: ShadowSidebarBadge? = nil) {
    self.title = title
    self.systemImage = systemImage
    self.badge = badge
  }

  public init(_ titleKey: LocalizedStringKey, systemImage: String, badge: ShadowSidebarBadge? = nil) {
    self.init(Text(titleKey), systemImage: systemImage, badge: badge)
  }

  public var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        // Beside its icon, a name breaks inside the word at the largest text sizes.
        VStack(alignment: .leading, spacing: Spacing.space1) {
          icon.accessibilityHidden(true)
          name
        }
        .accessibilityElement(children: .combine)
      } else {
        Label {
          name
        } icon: {
          icon
        }
      }
    }
    #if os(macOS)
      .badge(badge?.count ?? 0)
    #endif
  }

  private var icon: some View {
    Image(systemName: systemImage).foregroundStyle(ShadowProminenceStyle(.accentText))
  }

  private var name: some View {
    HStack(spacing: Spacing.space2) {
      title.frame(maxWidth: .infinity, alignment: .leading)
      #if !os(macOS)
        if let count = badge?.count {
          Text(count, format: .number)
            .monospacedDigit()
            .foregroundStyle(ShadowProminenceStyle(.textSecondary))
        }
      #endif
      if let alert = badge?.alertCount { ShadowBadge(count: alert) }
    }
  }
}

public struct ShadowSidebarHeader: View {
  private let title: Text

  public init(_ title: Text) {
    self.title = title
  }

  public init(_ titleKey: LocalizedStringKey) {
    self.init(Text(titleKey))
  }

  public var body: some View {
    title
      .shadowFont(ShadowDensity.current == .touch ? .footnote : .sectionHeader)
      .foregroundStyle(ShadowDensity.current == .touch ? ShadowColor.textTertiary : ShadowColor.textSecondary)
      .textCase(nil)
      .accessibilityAddTraits(.isHeader)
  }
}
