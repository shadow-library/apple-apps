import CryptoKit
import Foundation

import ShadowCore

public struct ReadingAsset: Equatable, Sendable {
  public let file: String
  public let sha256: String

  public init(file: String, sha256: String) {
    self.file = file
    self.sha256 = sha256
  }
}

public enum ReadingHash {
  private static let digits = Array("0123456789abcdef".utf8)
  private static let revisionDomain = "com.shadow.library.shadowreading.revision"

  public static func sha256Hex(_ data: Data) -> String {
    var text = [UInt8]()
    for byte in SHA256.hash(data: data) { text.append(contentsOf: [digits[Int(byte >> 4)], digits[Int(byte & 0x0F)]]) }
    return String(decoding: text, as: UTF8.self)
  }

  public static func revision(
    title: String, author: String?, language: String?, status: ReadingStatus?, description: String?, tags: [String]?, chapters: [ReadingManifest.Chapter],
    assets: [ReadingAsset] = []
  ) -> String {
    let listed = chapters.map { chapter in
      JSONValue.array([.string(chapter.id ?? ""), .int(Int64(chapter.number)), .string(chapter.title), .string(chapter.sha256 ?? "")])
    }
    let held = assets.sorted { $0.file.utf8.lexicographicallyPrecedes($1.file.utf8) }.map { JSONValue.array([.string($0.file), .string($0.sha256)]) }
    let preimage = JSONValue.array([
      .string(revisionDomain), .string(title), optional(author), optional(language), optional(status?.rawValue), optional(description),
      .array((tags ?? []).map(JSONValue.string)), .array(listed), .array(held),
    ])
    return sha256Hex(CanonicalJSON.encode(preimage))
  }

  private static func optional(_ value: String?) -> JSONValue {
    value.map(JSONValue.string) ?? .null
  }
}
