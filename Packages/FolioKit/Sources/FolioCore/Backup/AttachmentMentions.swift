import ShadowCore
import ShadowSync

/// The attachments records name, found by looking at their stored form, so that one named by a member only a newer build knows is found too.
struct AttachmentMentions: Sendable {
  private static let idLength = 64
  /// The members that hold nothing but an attachment's id, or a list of them.
  private static let members: Set<String> = ["blob", VersionField.bodyBlob.rawValue, VersionField.attachments.rawValue]

  /// Each attachment named where one belongs, with its file name, or an empty one.
  private(set) var declared: [BlobID: String] = [:]
  /// Text elsewhere that has the form of an id: a digest, or an attachment named in a way this build does not know.
  private(set) var possible = Set<BlobID>()

  init() {}

  init(_ values: [JSONValue]) {
    for value in values { scan(value, in: "") }
  }

  mutating func scan(_ fields: [String: JSONValue]) { scan(.object(fields), in: "") }

  private mutating func scan(_ json: JSONValue, in member: String) {
    switch json {
    case .string(let text):
      guard text.utf8.count == Self.idLength, let blob = BlobID(text) else { return }
      if Self.members.contains(member) { declare(blob, "") } else { possible.insert(blob) }
    case .array(let elements):
      for element in elements { scan(element, in: member) }
    case .object(let members):
      if let blob = members["blob"].flatMap(BlobID.init(stored:)), let name = members["name"]?.stringValue { declare(blob, name) }
      for (name, value) in members { scan(value, in: name) }
    case .null, .bool, .int: break
    }
  }

  /// One file under two names takes the lesser, so that an archive does not depend on the order members are read in.
  private mutating func declare(_ blob: BlobID, _ name: String) {
    guard let known = declared[blob], !known.isEmpty else {
      declared[blob] = name
      return
    }
    if !name.isEmpty, name < known { declared[blob] = name }
  }
}

extension JSONValue {
  func replacing(_ blobs: [BlobID: BlobID]) -> JSONValue {
    switch self {
    case .string(let text): BlobID(text).flatMap { blobs[$0] }.map { .string($0.description) } ?? self
    case .array(let elements): .array(elements.map { $0.replacing(blobs) })
    case .object(let members): .object(members.mapValues { $0.replacing(blobs) })
    case .null, .bool, .int: self
    }
  }
}

extension ContentBundle {
  var mentions: AttachmentMentions {
    var stored = templates.compactMap(\.keptIcon.stored)
    for content in pages.values { stored += content.attachmentHolders }
    return AttachmentMentions(stored)
  }

  func replacing(_ blobs: [BlobID: BlobID]) -> ContentBundle {
    guard !blobs.isEmpty else { return self }
    var bundle = self
    bundle.pages = pages.mapValues { $0.replacing(blobs) }
    for (index, template) in templates.enumerated() { bundle.templates[index].keptIcon = template.keptIcon.mapping { $0.replacing(blobs) } }
    return bundle
  }
}

extension PageContent {
  fileprivate var attachmentHolders: [JSONValue] {
    [page.keptIcon.stored, page.keptCover.stored].compactMap(\.self) + blocks.placed.values.map(\.block.attributes.stored) + cells.values.map(\.stored)
      + blocks.placed.values.flatMap { $0.block.text.spans.filter { !$0.style.rest.isEmpty }.map(\.stored) } + blockRests.values.flatMap(\.stored)
      + (database?.views ?? []).map(\.options.stored)
  }

  fileprivate func replacing(_ blobs: [BlobID: BlobID]) -> PageContent {
    var content = self
    content.page.keptIcon = page.keptIcon.mapping { $0.replacing(blobs) }
    content.page.keptCover = page.keptCover.mapping { $0.replacing(blobs) }
    for (id, entry) in blocks.placed {
      let isStyled = entry.block.text.spans.contains { !$0.style.rest.isEmpty }
      guard isStyled || !entry.block.attributes.isEmpty else { continue }
      content.blocks.update(id) { block in
        block.attributes.members = block.attributes.members.mapValues { $0.replacing(blobs) }
        if isStyled { block.text = block.text.mappingStyles { style in style.rest = style.rest.mapping { $0.replacing(blobs) } } }
      }
    }
    content.blockRests = blockRests.mapValues { rest in rest.mapping { $0.replacing(blobs) } }
    content.cells = cells.mapValues { $0.replacing(blobs) }
    for (index, view) in (database?.views ?? []).enumerated() { content.database?.views[index].options = view.options.replacing(blobs) }
    return content
  }
}

extension StoredValue {
  fileprivate func replacing(_ blobs: [BlobID: BlobID]) -> Self { Self(stored: stored.replacing(blobs)) ?? self }
}
