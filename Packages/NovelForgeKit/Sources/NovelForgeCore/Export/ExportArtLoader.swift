import Foundation
import ShadowStore

enum ExportArtLoader {
  static func load(_ source: PackageSource, from store: VaultStore) async -> ExportArt {
    guard let images = try? NovelImages(store: store) else { return ExportArt(missing: source.images.count) }
    let visible = Set(source.characters.map(\.entity))
    var art = ExportArt()
    var portraits = [String: [(position: Int, image: ExportImage)]]()
    var scenes = [(position: Int, scene: ExportScene)]()
    for record in source.images.sorted(by: { ($0.position, $0.image) < ($1.position, $1.image) }) {
      guard case .known(let role) = record.role else { continue }
      if role == .character, !visible.contains(record.entity ?? "") { continue }
      guard let image = await image(of: record, from: images) else {
        art.missing += 1
        continue
      }
      switch role {
      case .cover: art.cover = image
      case .character: portraits[record.entity ?? "", default: []].append((record.position, image))
      case .scene: scenes.append((record.position, ExportScene(chapter: record.chapter ?? 0, image: image)))
      }
    }
    art.characters = source.characters.sorted { $0.entity < $1.entity }.compactMap { character in
      guard let held = portraits[character.entity] else { return nil }
      return ExportCharacter(key: character.entity, name: character.name, appearance: character.appearance, images: held.map(\.image))
    }
    art.scenes = scenes.map(\.scene)
    return art
  }

  private static func image(of record: ImageRecord, from images: NovelImages) async -> ExportImage? {
    guard let url = await images.localURL(of: record), let data = try? Data(contentsOf: url), let type = ImageContentType(sniffing: data) else { return nil }
    return ExportImage(data: data, contentType: type, caption: record.caption)
  }
}
