import Foundation
import ShadowReading

/// What a novel's wiki file says, every value with the chapter that reveals it.
public struct NovelWiki: Decodable, Equatable, Sendable {
  public struct Value: Decodable, Hashable, Sendable {
    public let from: Int
    /// Nil once nothing may be said about it any more.
    public let text: String?

    private enum CodingKeys: String, CodingKey {
      case from
      case text = "is"
    }

    public init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      from = try container.count(.from, maximum: CatalogLimits.chapterNumber)
      text = try container.optionalText(.text, maximumBytes: CatalogLimits.descriptionBytes, multiline: true)
    }
  }

  struct Fact: Decodable, Equatable, Sendable {
    let name: String
    let values: [Value]

    private enum CodingKeys: String, CodingKey {
      case name, values
    }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      name = try container.text(.name)
      values = try container.decode([Value].self, forKey: .values)
    }
  }

  struct Picture: Decodable, Equatable, Sendable {
    let sha256: ContentDigest
    let from: Int

    private enum CodingKeys: String, CodingKey {
      case sha256, from
    }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      sha256 = try container.digest(.sha256)
      from = try container.count(.from, maximum: CatalogLimits.chapterNumber)
    }
  }

  struct Entry: Decodable, Equatable, Sendable {
    let id: String
    let kind: ReaderChoice<GalleryKind>
    let name: String
    let names: [Value]
    let about: [Value]
    let facts: [Fact]
    let images: [Picture]

    private enum CodingKeys: String, CodingKey {
      case id, kind, name, names, about, facts, images
    }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.rawValue(.id, maximumBytes: 256)
      kind = ReaderChoice(rawValue: try container.rawValue(.kind, maximumBytes: CatalogLimits.tagBytes))
      name = try container.text(.name)
      names = try container.decodeIfPresent([Value].self, forKey: .names) ?? []
      about = try container.decode([Value].self, forKey: .about)
      facts = try container.decodeIfPresent([Fact].self, forKey: .facts) ?? []
      images = try container.decodeIfPresent([Picture].self, forKey: .images) ?? []
    }
  }

  static let format = 1

  let entries: [Entry]

  private enum CodingKeys: String, CodingKey {
    case format, entries
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    guard try container.decode(Int.self, forKey: .format) == Self.format else { throw ContractViolation(reason: "its wiki is of a newer format") }
    let listed = try container.decode([LenientElement<Entry>].self, forKey: .entries).compactMap(\.value)
    guard listed.count <= CatalogLimits.wikiEntries else { throw ContractViolation(reason: "its wiki has more than \(CatalogLimits.wikiEntries) entries") }
    var ids = Set<String>()
    entries = listed.filter { ids.insert($0.id).inserted }
  }

  /// Nil for a file this version cannot read: a novel is worth reading without its wiki.
  public init?(json: String) {
    guard let wiki = try? JSONDecoder().decode(NovelWiki.self, from: Data(json.utf8)) else { return nil }
    self = wiki
  }
}

/// Where someone is in a novel.
public struct WikiPlace: Hashable, Sendable {
  public let chapter: Int
  public let isFinished: Bool
  public let first: Int

  public init(chapter: Int, isFinished: Bool, first: Int) {
    self.chapter = chapter
    self.isFinished = isFinished
    self.first = first
  }

  /// A chapter's news waits until the chapter is over, so the wiki never runs ahead of the page. The first chapter's shows from the start.
  func knows(_ from: Int) -> Bool { from <= first || from < chapter || (isFinished && from == chapter) }
}

public struct WikiPage: Hashable, Identifiable, Sendable {
  public struct Fact: Hashable, Sendable {
    public let name: String
    public let text: String
    /// The values it had before, oldest first.
    public let earlier: [NovelWiki.Value]
  }

  public let id: String
  public let kind: ReaderChoice<GalleryKind>
  public let name: String
  public let about: String
  public let facts: [Fact]
  public let picture: ContentDigest?
}

extension NovelWiki {
  public func pages(at place: WikiPlace) -> [WikiPage] {
    func known(_ values: [Value]) -> [Value] { values.filter { place.knows($0.from) }.sorted { $0.from < $1.from } }
    return entries.compactMap { entry in
      guard let about = known(entry.about).last?.text else { return nil }
      let facts = entry.facts.compactMap { fact -> WikiPage.Fact? in
        let values = known(fact.values)
        guard let text = values.last?.text else { return nil }
        return WikiPage.Fact(name: fact.name, text: text, earlier: values.dropLast().filter { $0.text != nil })
      }
      let picture = entry.images.filter { place.knows($0.from) }.max { $0.from < $1.from }
      return WikiPage(id: entry.id, kind: entry.kind, name: known(entry.names).last?.text ?? entry.name, about: about, facts: facts, picture: picture?.sha256)
    }
  }
}
