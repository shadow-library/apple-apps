import Foundation

/// The app supplies it from the volume's available capacity; reading that capacity is a required-reason API, so the core never reads it itself.
public protocol StorageSpace: Sendable {
  func availableBytes(at directory: URL) -> Int?
}
