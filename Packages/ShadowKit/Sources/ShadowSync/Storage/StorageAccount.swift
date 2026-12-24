import Foundation

/// Who is signed in to a storage, as the storage itself tells one account from another. `label`, the name or address the owner knows the account by, is for the owner's
/// eyes alone: no description shows it, and nothing logs, syncs or exports it.
public struct StorageAccount: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public static let maximumLabelLength = 256

  public let id: String
  public let label: String?

  /// Nil without an id. A label is kept without its control characters, at most `maximumLabelLength` long, and an empty one is none.
  public init?(id: String, label: String? = nil) {
    guard !id.isEmpty else { return nil }
    let shown = String(String.UnicodeScalarView((label ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
    let trimmed = String(shown.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maximumLabelLength))
    self.id = id
    self.label = trimmed.isEmpty ? nil : trimmed
  }

  public var description: String { "StorageAccount(<redacted>)" }

  public var debugDescription: String { description }

  public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
