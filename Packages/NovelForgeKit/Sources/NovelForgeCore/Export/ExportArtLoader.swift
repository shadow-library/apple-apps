import Foundation
import ShadowReading
import ShadowStore

enum ExportArtLoader {
  static func load(_ source: PackageSource, from store: VaultStore) async -> ExportArt {
    guard let images = try? NovelImages(store: store) else { return ExportArt(missing: source.images.count) }
    let visible = Set(source.entities.map(\.entity))
    var art = ExportArt()
    var pictures = [String: [ExportImage]]()
    for record in source.images.sorted(by: { ($0.position, $0.image) < ($1.position, $1.image) }) {
      guard case .known(let role) = record.role else { continue }
      let entity = record.entity ?? ""
      if record.isPicture(of: entity), !visible.contains(entity) { continue }
      guard let image = await image(of: record, from: images) else {
        art.missing += 1
        continue
      }
      switch role {
      case .cover: art.cover = image
      case .character, .reference: pictures[entity, default: []].append(image)
      case .scene: art.scenes.append(ExportScene(chapter: record.chapter ?? 0, image: image))
      }
    }
    for entity in source.entities.sorted(by: { $0.entity < $1.entity }) {
      guard let held = pictures[entity.entity] else { continue }
      if entity.type == .known(.character) {
        art.characters.append(ExportCharacter(key: entity.entity, name: entity.name, appearance: entity.appearance, images: held))
      } else {
        art.references.append(ExportReference(kind: kind(of: entity), key: entity.entity, name: entity.name, description: entity.appearance, images: held))
      }
    }
    return art
  }

  private static func kind(of entity: EntityRecord) -> ReadingReferenceKind {
    guard case .known(let type) = entity.type else { return .concept }
    return switch type {
    case .faction: .faction
    case .location: .location
    case .item: .item
    case .powerRule: .power
    case .concept, .character: .concept
    }
  }

  private static func image(of record: ImageRecord, from images: NovelImages) async -> ExportImage? {
    guard let url = await images.localURL(of: record), let data = try? Data(contentsOf: url), let type = ImageContentType(sniffing: data) else { return nil }
    return ExportImage(data: data, contentType: type, caption: record.caption, key: record.image)
  }
}
