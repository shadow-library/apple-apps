import ShadowCore
import ShadowReading

public enum GalleryKind: String, CaseIterable, Sendable {
  case character
  case location
  case item
  case faction
  case creature
  case power
  case concept
}

public enum CharacterRole: String, CaseIterable, Sendable {
  case maleLead = "male lead"
  case femaleLead = "female lead"
  case side
}

public struct GalleryPicture: ReaderValue, Hashable {
  public let sha256: ContentDigest
  public let caption: String?

  public init(sha256: ContentDigest, caption: String? = nil) {
    self.sha256 = sha256
    self.caption = caption
  }

  public init?(stored: JSONValue) {
    let read = ReaderMemberReader<GalleryPictureField>.nested(stored) { reader throws(ReaderUnreadable) in
      GalleryPicture(sha256: try reader.required(.sha256), caption: try reader.optional(.caption))
    }
    guard let read else { return nil }
    self = read
  }

  public var stored: JSONValue {
    var members = ReaderMembers<GalleryPictureField>()
    members.put(.sha256, sha256)
    members.put(.caption, caption)
    return members.json
  }
}

/// Someone or something the novel shows reference pictures of. It names its pictures by digest, so one picture can show several entries.
public struct GalleryEntry: ReaderValue, Hashable {
  public let kind: ReaderChoice<GalleryKind>
  public let role: ReaderChoice<CharacterRole>?
  public let name: String
  public let description: String?
  public let firstChapter: Int?
  public let pictures: [GalleryPicture]

  public init(
    kind: ReaderChoice<GalleryKind>, role: ReaderChoice<CharacterRole>? = nil, name: String, description: String? = nil, firstChapter: Int? = nil,
    pictures: [GalleryPicture]
  ) {
    self.kind = kind
    self.role = role
    self.name = name
    self.description = description
    self.firstChapter = firstChapter
    self.pictures = pictures
  }

  public init?(stored: JSONValue) {
    let read = ReaderMemberReader<GalleryEntryField>.nested(stored) { reader throws(ReaderUnreadable) in
      GalleryEntry(
        kind: try reader.required(.kind), role: try reader.optional(.role), name: try reader.required(.name), description: try reader.optional(.description),
        firstChapter: try reader.optional(.firstChapter, within: Counts.natural), pictures: try reader.required(.pictures))
    }
    guard let read else { return nil }
    self = read
  }

  public var stored: JSONValue {
    var members = ReaderMembers<GalleryEntryField>()
    members.put(.kind, kind)
    members.put(.role, role)
    members.put(.name, name)
    members.put(.description, description)
    members.put(.firstChapter, firstChapter)
    members.put(.pictures, pictures)
    return members.json
  }
}

/// An entry with the stored images its pictures name, in the entry's order.
public struct GalleryItem: Hashable, Sendable, Identifiable {
  public struct Picture: Hashable, Sendable, Identifiable {
    public let image: BookImageRecord
    public let caption: String?

    public var id: ContentDigest { image.sha256 }

    public static func == (lhs: Picture, rhs: Picture) -> Bool { lhs.image == rhs.image && lhs.caption == rhs.caption }

    public func hash(into hasher: inout Hasher) { hasher.combine(image.sha256) }
  }

  public let id: Int
  public let kind: ReaderChoice<GalleryKind>
  public let role: ReaderChoice<CharacterRole>?
  public let name: String
  public let description: String?
  public let firstChapter: Int?
  public let pictures: [Picture]
}

extension BookImageRecord {
  /// What chapter text may name the image by.
  public var references: [String] { [sha256.hex] + files }
}

extension ContentListing {
  /// A novel imported before galleries were kept shows its character images under the names stored as their captions.
  public var gallery: [GalleryItem] {
    guard let book else { return [] }
    let shown: [BookImageRole] = [.character, .reference]
    let pictured = images.filter { image in image.role.known.map(shown.contains) ?? false }
    let byDigest = Dictionary(pictured.map { ($0.sha256, $0) }) { first, _ in first }
    let entries = book.gallery.isEmpty ? Self.captioned(pictured) : book.gallery
    return entries.enumerated().compactMap { index, entry in
      let pictures = entry.pictures.compactMap { picture in byDigest[picture.sha256].map { GalleryItem.Picture(image: $0, caption: picture.caption) } }
      guard !pictures.isEmpty else { return nil }
      return GalleryItem(
        id: index, kind: entry.kind, role: entry.role, name: entry.name, description: entry.description, firstChapter: entry.firstChapter, pictures: pictures)
    }
  }

  private static func captioned(_ images: [BookImageRecord]) -> [GalleryEntry] {
    var order = [String]()
    var pictures = [String: [GalleryPicture]]()
    for image in images where image.role.known == .character {
      guard let name = image.caption, !name.isEmpty else { continue }
      if pictures[name] == nil { order.append(name) }
      pictures[name, default: []].append(GalleryPicture(sha256: image.sha256))
    }
    return order.map { GalleryEntry(kind: .known(.character), name: $0, pictures: pictures[$0] ?? []) }
  }
}
