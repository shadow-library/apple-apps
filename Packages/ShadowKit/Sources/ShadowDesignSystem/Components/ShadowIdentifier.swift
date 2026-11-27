import SwiftUI

nonisolated public enum ShadowIdentifier {
  public enum Part: String, Sendable, CaseIterable {
    case dismiss
    case remove
  }

  public static func child(_ parent: String?, _ part: Part) -> String? {
    parent.map { "\($0).\(part.rawValue)" }
  }
}

extension View {
  @ViewBuilder
  func shadowIdentifier(_ identifier: String?) -> some View {
    if let identifier {
      accessibilityIdentifier(identifier)
    } else {
      self
    }
  }
}
