public protocol FolioField: RawRepresentable, CaseIterable, Hashable, Sendable where RawValue == String {}

public enum CommonField: String, FolioField {
  case naturalKey = "natural_key"
  /// Absent while the record was never removed. A removed block may say here which of its texts were seen going (`BlockRecord.remove(_:seeing:in:)`).
  case removed
}

public enum PageField: String, FolioField {
  case variant
  case createdAt = "created_at"
  case editedAt = "edited_at"
  case title
  case icon
  case cover
  /// Container, parent and rank in one value, so that two devices moving one page never leave it half moved.
  case place
  case summary
  case favorite
  case layout
  case locked
  case trashed
}

public enum BlockField: String, FolioField {
  /// Page, parent block and rank in one value, so that a move is atomic.
  case place
  case type
  case text
  case attributes
  case checked
}

public enum TagField: String, FolioField {
  case name
  case color
}

public enum PageTagField: String, FolioField {
  case addedAt = "added_at"
}

public enum PropertyField: String, FolioField {
  case database
  case name
  case type
  case config
  case rank
}

public enum OptionField: String, FolioField {
  case property
  case name
  case color
  case group
  case rank
}

public enum CellField: String, FolioField {
  case value
}

public enum ViewField: String, FolioField {
  case database
  case name
  case layout
  case filter
  case sorts
  case grouping
  case columns
  case options
  case rank
}

public enum TemplateField: String, FolioField {
  case variant
  case root
  case database
  case name
  case icon
  case summary
  case form
  case recurrence
  case destination
  case rank
}

public enum VersionField: String, FolioField {
  case page
  case createdAt = "created_at"
  case reason
  case name
  case title
  case digest
  case blockCount = "block_count"
  /// Every blob the snapshot names, since a name inside another blob keeps no blob alive.
  case attachments
  case body
  case bodyBlob = "body_blob"
}

public enum ConflictField: String, FolioField {
  case page
  case block
  /// The caption or cell the text is of; absent for a block's own text.
  case place
  case text
  case keptAt = "kept_at"
}

public enum SettingsField: String, FolioField {
  case name
  case icon
  case weekStart = "week_start"
  case trashDays = "trash_days"
  case starterAdded = "starter_added"
  case quickNoteTemplate = "quick_note_template"
}
