import FolioCore
import Foundation

/// A template the owner can start from: one of their own, or a built-in one that joins their own when it is used.
nonisolated enum TemplateChoice: Hashable, Sendable, Identifiable {
  case own(TemplateID)
  case gallery(GalleryTemplate)

  var id: Self { self }

  var text: String {
    switch self {
    case .own(let id): "own/\(id.text)"
    case .gallery(let template): "gallery/\(template.rawValue)"
    }
  }
}

/// A template as the picker lists it.
nonisolated struct TemplateEntry: Equatable, Sendable, Identifiable {
  let choice: TemplateChoice
  let name: String
  let summary: String
  let icon: PageIcon?
  let variant: TemplateVariant
  var isRepeating = false

  var id: TemplateChoice { choice }

  init(choice: TemplateChoice, name: String, summary: String = "", icon: PageIcon? = nil, variant: TemplateVariant, isRepeating: Bool = false) {
    self.choice = choice
    self.name = name
    self.summary = summary
    self.icon = icon
    self.variant = variant
    self.isRepeating = isRepeating
  }

  /// Nil for a kind only a newer version of the app can use.
  init?(_ template: TemplateSummary) {
    guard let variant = template.variant else { return nil }
    self.init(
      choice: .own(template.id), name: template.name, summary: template.summary, icon: template.icon, variant: variant, isRepeating: template.recurrence != nil)
  }

  init(_ template: GalleryTemplate) {
    self.init(
      choice: .gallery(template), name: template.name, summary: template.summary, icon: template.icon, variant: template.variant, isRepeating: template.repeatsByItself)
  }

  func matches(_ words: [String]) -> Bool { Self.matches(words, name: name, summary: summary) }

  static func matches(_ words: [String], name: String, summary: String) -> Bool {
    words.allSatisfy { word in name.localizedStandardContains(word) || summary.localizedStandardContains(word) }
  }
}

nonisolated extension GalleryTemplate {
  /// It makes pages by itself from the day it is added, in a folder it brings along.
  var repeatsByItself: Bool { self == .dailyJournal }
}

nonisolated struct TemplateEntrySection: Equatable, Identifiable {
  enum Kind: Hashable {
    case recent
    /// Templates of the database a row is made in.
    case rows
    case own
    case blocks
    case gallery
  }

  let kind: Kind
  let entries: [TemplateEntry]

  var id: Kind { kind }
}

/// Which templates fit a place, and how the picker groups them.
nonisolated enum TemplateCatalog {
  /// Below this many templates of one's own a list of recent ones only repeats what is already in sight.
  static let recentThreshold = 6

  static func sections(
    for target: TemplateTarget, own: [TemplateEntry], rows: [TemplateEntry] = [], gallery: [TemplateEntry] = GalleryTemplate.allCases.map(TemplateEntry.init),
    recent: [TemplateID] = [], search: String = ""
  ) -> [TemplateEntrySection] {
    let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
    let own = own.filter { fits($0, target) }
    // A built-in template that was added before stands among the owner's, where it may have been changed since.
    let offered = gallery.filter { entry in fits(entry, target) && !own.contains { $0.name == entry.name && $0.variant == entry.variant } }
    let pages = own.filter { $0.variant != .block }
    let recents = own.count < recentThreshold || !words.isEmpty ? [] : recent.compactMap { id in own.first { $0.choice == .own(id) } }
    let sections: [(TemplateEntrySection.Kind, [TemplateEntry])] = [
      (.recent, recents), (.rows, rows.filter { fits($0, target) }), (.blocks, own.filter { $0.variant == .block }), (.own, pages), (.gallery, offered),
    ]
    return sections.compactMap { kind, entries in
      let found = entries.filter { $0.matches(words) }
      return found.isEmpty ? nil : TemplateEntrySection(kind: kind, entries: found)
    }
  }

  static func fits(_ entry: TemplateEntry, _ target: TemplateTarget) -> Bool {
    switch target {
    case .newRow, .newPage(.database): entry.variant == .page && !isRepeatingGallery(entry)
    case .newPage: entry.variant != .block
    // Pages that a built-in template makes by itself have no place inside another page.
    case .blocks: entry.variant != .database && !isRepeatingGallery(entry)
    }
  }

  private static func isRepeatingGallery(_ entry: TemplateEntry) -> Bool {
    if case .gallery = entry.choice { entry.isRepeating } else { false }
  }
}

/// The templates used last on this device, newest first.
nonisolated enum RecentTemplates {
  static let key = "com.shadow.apps.folio.templates.recent"
  static let limit = 4

  static func adding(_ template: TemplateID, to recent: [TemplateID]) -> [TemplateID] {
    Array(([template] + recent.filter { $0 != template }).prefix(limit))
  }

  static func load(from defaults: UserDefaults) -> [TemplateID] { (defaults.stringArray(forKey: key) ?? []).compactMap { TemplateID($0) } }

  static func add(_ template: TemplateID, to defaults: UserDefaults) {
    defaults.set(adding(template, to: load(from: defaults)).map(\.text), forKey: key)
  }
}
