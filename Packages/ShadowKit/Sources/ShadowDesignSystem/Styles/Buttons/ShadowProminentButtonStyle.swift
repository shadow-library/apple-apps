import SwiftUI

/// The system's prominent button. It sets its own fill and label: the touch tint is a text colour, too light under white, and the system picks the label from
/// the tint's luminance.
public struct ShadowProminentButtonStyle: PrimitiveButtonStyle {
  public init() {}

  public func makeBody(configuration: Configuration) -> some View {
    ShadowProminentButton(configuration: configuration)
      .buttonStyle(.borderedProminent)
  }
}

extension PrimitiveButtonStyle where Self == ShadowProminentButtonStyle {
  /// Use it wherever `.borderedProminent` would go.
  public static var shadowProminent: Self { Self() }
}

struct ShadowProminentButton: View {
  let configuration: PrimitiveButtonStyleConfiguration

  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Button(role: configuration.role, action: configuration.trigger) {
      configuration.label.foregroundStyle(Self.label(isEnabled: isEnabled).color)
    }
    .tint(Self.fill(isDestructive: configuration.role == .destructive).color)
  }

  nonisolated static func label(isEnabled: Bool) -> ShadowColorToken { isEnabled ? .onAccent : .textSecondary }

  nonisolated static func fill(isDestructive: Bool) -> ShadowColorToken { isDestructive ? .dangerSolid : .accent }
}
