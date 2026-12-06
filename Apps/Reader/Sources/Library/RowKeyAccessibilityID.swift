import CryptoKit
import Foundation

/// A row id's key is kebab-case; a novel or chapter id may hold any text, so one that does not survive folding as it is keeps a digest of the original.
nonisolated enum RowKey {
  static func make(_ text: String) -> String {
    let lowered = text.lowercased()
    var key = ""
    var pendingDash = false
    for scalar in lowered.unicodeScalars {
      if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
        if pendingDash, !key.isEmpty { key.append("-") }
        key.unicodeScalars.append(scalar)
        pendingDash = false
      } else {
        pendingDash = true
      }
    }
    if key == text { return key }
    let digest = SHA256.hash(data: Data(text.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    return key.isEmpty ? digest : "\(key)-\(digest)"
  }

  static func make(_ id: UUID) -> String { id.uuidString.lowercased() }
}
