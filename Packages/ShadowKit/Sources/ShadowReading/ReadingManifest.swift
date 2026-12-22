import Foundation

/// `manifest.json` of a reading package. A reader ignores members it does not know, so a later version only adds members; `version` rises only when a member
/// changes meaning or goes.
public struct ReadingManifest: Codable, Equatable, Sendable {
  public static let format = ShadowReading.manifestFormat
  public static let currentVersion = ShadowReading.manifestVersion

  public struct Novel: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let description: String?
    public let tags: [String]?
    public let author: String?
    public let language: String?
    public let status: ReadingStatus?
    public let plannedChapters: Int?
    public let revision: String?
    public let kind: ReadingKind?
    public let direction: ReadingDirection?

    public init(
      id: String, title: String, description: String? = nil, tags: [String]? = nil, author: String? = nil, language: String? = nil, status: ReadingStatus? = nil,
      plannedChapters: Int? = nil, revision: String? = nil, kind: ReadingKind? = nil, direction: ReadingDirection? = nil
    ) {
      self.id = id
      self.title = title
      self.description = description
      self.tags = tags
      self.author = author
      self.language = language
      self.status = status
      self.plannedChapters = plannedChapters
      self.revision = revision
      self.kind = kind
      self.direction = direction
    }

    public var effectiveKind: ReadingKind { kind ?? .text }
  }

  public struct Chapter: Codable, Equatable, Sendable {
    public let number: Int
    public let title: String
    public let file: String
    public let summary: String?
    public let wordCount: Int
    public let id: String?
    public let sha256: String?

    public init(number: Int, title: String, file: String, summary: String? = nil, wordCount: Int, id: String? = nil, sha256: String? = nil) {
      self.number = number
      self.title = title
      self.file = file
      self.summary = summary
      self.wordCount = wordCount
      self.id = id
      self.sha256 = sha256
    }
  }

  public struct Picture: Codable, Equatable, Sendable {
    public let file: String
    public let caption: String?

    public init(file: String, caption: String? = nil) {
      self.file = file
      self.caption = caption
    }
  }

  public struct Character: Codable, Equatable, Sendable {
    public let name: String
    public let appearance: String?
    public let images: [Picture]
    /// The first listed chapter that names the character, so a reader can hold the picture back until then.
    public let firstChapter: Int?

    public init(name: String, appearance: String? = nil, images: [Picture], firstChapter: Int? = nil) {
      self.name = name
      self.appearance = appearance
      self.images = images
      self.firstChapter = firstChapter
    }
  }

  /// Reference pictures of a place, an item or anything else that is not a character.
  public struct Reference: Codable, Equatable, Sendable {
    public let kind: ReadingReferenceKind
    public let name: String
    public let description: String?
    public let images: [Picture]
    public let firstChapter: Int?

    public init(kind: ReadingReferenceKind, name: String, description: String? = nil, images: [Picture], firstChapter: Int? = nil) {
      self.kind = kind
      self.name = name
      self.description = description
      self.images = images
      self.firstChapter = firstChapter
    }
  }

  public struct Scene: Codable, Equatable, Sendable {
    public let chapter: Int
    public let file: String
    public let caption: String?

    public init(chapter: Int, file: String, caption: String? = nil) {
      self.chapter = chapter
      self.file = file
      self.caption = caption
    }
  }

  public let format: String
  public let version: Int
  public let generatedAt: String
  public let novel: Novel
  public let cover: String?
  public let chapters: [Chapter]
  public let characters: [Character]
  public let scenes: [Scene]
  public let references: [Reference]?

  public init(
    format: String = ReadingManifest.format, version: Int = ReadingManifest.currentVersion, generatedAt: String, novel: Novel, cover: String? = nil, chapters: [Chapter],
    characters: [Character] = [], scenes: [Scene] = [], references: [Reference]? = nil
  ) {
    self.format = format
    self.version = version
    self.generatedAt = generatedAt
    self.novel = novel
    self.cover = cover
    self.chapters = chapters
    self.characters = characters
    self.scenes = scenes
    self.references = references
  }
}
