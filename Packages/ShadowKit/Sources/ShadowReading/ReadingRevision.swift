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

/// What a reader shows beside a picture, so a new caption or description is a new revision though no file changed.
public struct ReadingPictureText: Equatable, Sendable {
  public let file: String
  public let kind: String
  public let name: String?
  public let description: String?
  public let caption: String?
  public let firstChapter: Int?

  public init(file: String, kind: String, name: String? = nil, description: String? = nil, caption: String? = nil, firstChapter: Int? = nil) {
    self.file = file
    self.kind = kind
    self.name = name
    self.description = description
    self.caption = caption
    self.firstChapter = firstChapter
  }
}

extension ReadingManifest {
  public var pictureTexts: [ReadingPictureText] { Self.pictureTexts(characters: characters, references: references ?? [], scenes: scenes) }

  public static func pictureTexts(characters: [Character], references: [Reference], scenes: [Scene]) -> [ReadingPictureText] {
    let portraits = characters.flatMap { character in
      character.images.map {
        ReadingPictureText(file: $0.file, kind: "character", name: character.name, description: character.appearance, caption: $0.caption, firstChapter: character.firstChapter)
      }
    }
    let pictures = references.flatMap { reference in
      reference.images.map {
        ReadingPictureText(
          file: $0.file, kind: reference.kind.rawValue, name: reference.name, description: reference.description, caption: $0.caption, firstChapter: reference.firstChapter)
      }
    }
    return portraits + pictures + scenes.map { ReadingPictureText(file: $0.file, kind: "scene", caption: $0.caption, firstChapter: $0.chapter) }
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
    assets: [ReadingAsset] = [], pictures: [ReadingPictureText] = []
  ) -> String {
    let listed = chapters.map { chapter in
      JSONValue.array([.string(chapter.id ?? ""), .int(Int64(chapter.number)), .string(chapter.title), .string(chapter.sha256 ?? "")])
    }
    let held = assets.sorted { $0.file.utf8.lexicographicallyPrecedes($1.file.utf8) }.map { JSONValue.array([.string($0.file), .string($0.sha256)]) }
    var preimage: [JSONValue] = [
      .string(revisionDomain), .string(title), optional(author), optional(language), optional(status?.rawValue), optional(description),
      .array((tags ?? []).map(JSONValue.string)), .array(listed), .array(held),
    ]
    if !pictures.isEmpty {
      preimage.append(
        .array(
          pictures.map { picture in
            .array([
              .string(picture.file), .string(picture.kind), optional(picture.name), optional(picture.description), optional(picture.caption),
              picture.firstChapter.map { .int(Int64($0)) } ?? .null,
            ])
          }))
    }
    return sha256Hex(CanonicalJSON.encode(.array(preimage)))
  }

  private static func optional(_ value: String?) -> JSONValue {
    value.map(JSONValue.string) ?? .null
  }
}
