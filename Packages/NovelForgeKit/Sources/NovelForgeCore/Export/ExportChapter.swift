import Foundation
import ShadowReading

public struct ExportChapter: Sendable, Equatable {
  public let id: String?
  public let number: Int
  public let title: String?
  public let content: String
  public let summary: String?

  public init(number: Int, title: String?, content: String, summary: String? = nil, id: String? = nil) {
    self.id = id
    self.number = number
    self.title = title
    self.content = content
    self.summary = summary
  }
}

public struct ExportNovel: Sendable, Equatable {
  public let id: UUID
  public let name: String
  public let title: String?
  public let brief: String?
  public let premise: String?
  public let themes: [String]?

  public init(id: UUID, name: String, title: String? = nil, brief: String? = nil, premise: String? = nil, themes: [String]? = nil) {
    self.id = id
    self.name = name
    self.title = title
    self.brief = brief
    self.premise = premise
    self.themes = themes
  }
}

public struct ExportImage: Sendable, Equatable {
  /// The `ImageRecord`'s key, by which a chapter's text places the image.
  public let key: String?
  public let data: Data
  public let contentType: ImageContentType
  public let caption: String?

  public init(data: Data, contentType: ImageContentType, caption: String? = nil, key: String? = nil) {
    self.key = key
    self.data = data
    self.contentType = contentType
    self.caption = caption
  }
}

public struct ExportCharacter: Sendable, Equatable {
  public let key: String
  public let name: String
  public let appearance: String?
  public let images: [ExportImage]

  public init(key: String, name: String, appearance: String? = nil, images: [ExportImage] = []) {
    self.key = key
    self.name = name
    self.appearance = appearance
    self.images = images
  }
}

/// Pictures of a story bible entry that is not a character.
public struct ExportReference: Sendable, Equatable {
  public let kind: ReadingReferenceKind
  public let key: String
  public let name: String
  public let description: String?
  public let images: [ExportImage]

  public init(kind: ReadingReferenceKind, key: String, name: String, description: String? = nil, images: [ExportImage] = []) {
    self.kind = kind
    self.key = key
    self.name = name
    self.description = description
    self.images = images
  }
}

public struct ExportScene: Sendable, Equatable {
  public let chapter: Int
  public let image: ExportImage

  public init(chapter: Int, image: ExportImage) {
    self.chapter = chapter
    self.image = image
  }
}

public struct ExportArt: Sendable, Equatable {
  public var cover: ExportImage?
  public var characters: [ExportCharacter]
  public var references: [ExportReference]
  public var scenes: [ExportScene]
  public var missing: Int

  public init(cover: ExportImage? = nil, characters: [ExportCharacter] = [], references: [ExportReference] = [], scenes: [ExportScene] = [], missing: Int = 0) {
    self.cover = cover
    self.characters = characters
    self.references = references
    self.scenes = scenes
    self.missing = missing
  }

  public static let none = ExportArt()
}
