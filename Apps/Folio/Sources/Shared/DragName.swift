import Foundation

/// Says which of the app's own things a drag carries, as a type of its own on the provider, since its types are all that can be read while a drag goes on. A list on
/// iOS asks other rows for what they carry too while one is dragged, so whoever was asked last need not be what the finger holds.
nonisolated enum DragName {
  private static let prefix = "com.shadow.apps.folio.dragged."

  /// In lowercase letters, digits, dots and hyphens, as a type is written.
  static func put(_ name: String, on provider: NSItemProvider) {
    provider.registerDataRepresentation(forTypeIdentifier: prefix + name, visibility: .all) { @Sendable completion in
      completion(Data(), nil)
      return nil
    }
  }

  static func names(in providers: [NSItemProvider]) -> [String] {
    providers.flatMap(\.registeredTypeIdentifiers).compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil }
  }
}
