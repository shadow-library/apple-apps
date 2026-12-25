import FolioCore

/// What Quick Note begins with, which the settings name for every device.
nonisolated enum QuickNote: Equatable, Sendable {
  case blank
  /// One with questions asks them first.
  case template(TemplateID, hasForm: Bool)

  /// A template that was deleted, or has not arrived on this device yet, leaves an empty page: whoever wants to write something down is not kept from it. The choice
  /// stays, so that it counts again once the template is back.
  init(_ chosen: TemplateID?, among templates: [TemplateSummary]) {
    self = templates.first { $0.id == chosen }.map { .template($0.id, hasForm: $0.hasForm) } ?? .blank
  }

  static func load(in reads: IndexReads) throws(FolioError) -> QuickNote {
    QuickNote(try reads.settings().quickNoteTemplate, among: try TemplateList.load(in: reads).pages)
  }
}
