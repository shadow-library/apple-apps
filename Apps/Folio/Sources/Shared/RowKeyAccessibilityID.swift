import CryptoKit
import Foundation

/// The last part of a row's identifier. Words the owner wrote are folded to lowercase letters, digits and hyphens, and keep a short digest when folding loses
/// something, so that two rows never share a key.
nonisolated enum RowKey {
  static func make(_ id: UUID) -> String { id.uuidString.lowercased() }

  static func make(_ text: String) -> String {
    let words = text.lowercased().unicodeScalars.split { !isKept($0) }.map { String(String.UnicodeScalarView($0)) }
    let folded = words.joined(separator: "-")
    guard folded != text else { return folded }
    let digest = SHA256.hash(data: Data(text.utf8)).prefix(4).map { byte in (byte < 16 ? "0" : "") + String(byte, radix: 16) }.joined()
    return folded.isEmpty ? digest : "\(folded)-\(digest)"
  }

  /// For keys that are words of this app and never the owner's, such as the name of a command.
  static func name(_ key: String) -> String { key.lowercased().replacing("_", with: "-").replacing(".", with: "-") }

  private static func isKept(_ scalar: Unicode.Scalar) -> Bool { ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) }
}
