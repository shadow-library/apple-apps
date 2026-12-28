import Foundation
import ReaderCore

nonisolated enum GalleryGroup: Int, CaseIterable, Identifiable {
  case characters
  case places
  case items
  case groups
  case creatures
  case powers
  case concepts
  case others

  /// The world and its powers are what a reader forgets first.
  static let wikiOrder: [GalleryGroup] = [.concepts, .powers, .characters, .groups, .places, .items, .creatures, .others]

  var id: Self { self }

  init(_ kind: ReaderChoice<GalleryKind>) {
    self =
      switch kind.known {
      case .character: .characters
      case .location: .places
      case .item: .items
      case .faction: .groups
      case .creature: .creatures
      case .power: .powers
      case .concept: .concepts
      case nil: .others
      }
  }
}

/// What the gallery may show at the reader's place: entries and scenes from chapters past the furthest one read wait until the reader asks for them.
nonisolated struct NovelGalleryContent: Equatable {
  struct Section: Equatable, Identifiable {
    let group: GalleryGroup
    let items: [GalleryItem]

    var id: GalleryGroup { group }
  }

  let sections: [Section]
  let pictures: [BookImageRecord]
  let laterCount: Int

  var isEmpty: Bool { sections.isEmpty && pictures.isEmpty && laterCount == 0 }

  init(listing: ContentListing, furthest: ChapterID?, showsLater: Bool) {
    let chapters = listing.chapters.map(\.record)
    let numbers = Dictionary(chapters.map { ($0.chapter, $0.number) }) { first, _ in first }
    let reached = furthest.flatMap { numbers[$0] } ?? chapters.first?.number ?? 0
    let entries = listing.gallery
    let illustrations = listing.images.filter { $0.blob != nil && ($0.role.known == .cover || $0.role.known == .scene) }

    let shownEntries = entries.filter { showsLater || ($0.firstChapter ?? reached) <= reached }
    let shownPictures = illustrations.filter { showsLater || ($0.chapter.flatMap { numbers[$0] } ?? reached) <= reached }
    let grouped = Dictionary(grouping: shownEntries) { GalleryGroup($0.kind) }
    sections = GalleryGroup.allCases.compactMap { group in grouped[group].map { Section(group: group, items: $0) } }
    pictures = shownPictures
    laterCount = entries.count - shownEntries.count + illustrations.count - shownPictures.count
  }
}
