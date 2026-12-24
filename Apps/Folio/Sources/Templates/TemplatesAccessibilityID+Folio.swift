import FolioCore

nonisolated extension TemplatesAccessibilityID {
  static func card(_ template: TemplateID) -> String { "folio.templates.list.card.row.\(RowKey.make(template.uuid))" }
  static func repeating(_ template: TemplateID) -> String { "folio.templates.list.repeating.row.\(RowKey.make(template.uuid))" }
  static func gallery(_ template: GalleryTemplate) -> String { "folio.templates.gallery.card.row.\(RowKey.make(template.rawValue))" }
  static func galleryAdd(_ template: GalleryTemplate) -> String { "folio.templates.gallery.add.row.\(RowKey.make(template.rawValue))" }
  static func deletedRestore(_ template: TemplateID) -> String { "folio.templates.deleted.restore.row.\(RowKey.make(template.uuid))" }
  static func deletedRemove(_ template: TemplateID) -> String { "folio.templates.deleted.remove.row.\(RowKey.make(template.uuid))" }
  static func section(_ block: BlockID) -> String { "folio.templates.setup.section.row.\(RowKey.make(block.uuid))" }
  static func use(_ page: PageID) -> String { "folio.templates.setup.use.row.\(RowKey.make(page.uuid))" }

  /// A template can stand in the picker twice, once among those used last.
  static func pickerRow(_ choice: TemplateChoice, in kind: TemplateEntrySection.Kind) -> String {
    let part = kind == .recent ? "recent" : "entry"
    return switch choice {
    case .own(let id): "folio.templates.picker.\(part).row.\(RowKey.make(id.uuid))"
    case .gallery(let template): "folio.templates.picker.\(part).row.\(RowKey.make(template.rawValue))"
    }
  }
}
