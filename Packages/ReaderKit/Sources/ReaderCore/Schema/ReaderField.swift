public protocol ReaderField: RawRepresentable, CaseIterable, Hashable, Sendable where RawValue == String {}

enum CommonField: String {
  case naturalKey = "natural_key"
  case removed
}

public enum WorkField: String, ReaderField {
  case title
  case author
  case kind
  case publicationStatus = "publication_status"
  case revision
  case chapterCount = "chapter_count"
  case plannedChapters = "planned_chapters"
  case tags
  case coverThumb = "cover_thumb"
  case source
  case followed
}

public enum WorkSourceMember: String, ReaderField {
  case source
  case path
}

public enum ProgressField: String, ReaderField {
  case chapterID = "chapter_id"
  case fraction
  case paragraphIndex = "paragraph_index"
  case paragraphHash = "paragraph_hash"
  case updatedAtMillis = "updated_at_millis"
  case deviceName = "device_name"
  case furthestChapterID = "furthest_chapter_id"
  case furthestFraction = "furthest_fraction"
}

public enum StatusField: String, ReaderField {
  case status
  case rating
  case shelves
  case addedAtMillis = "added_at_millis"
  case finishedAtMillis = "finished_at_millis"
}

public enum ShelfField: String, ReaderField {
  case name
  case order
}

public enum BookmarkField: String, ReaderField {
  case work
  case chapterID = "chapter_id"
  case paragraphIndex = "paragraph_index"
  case paragraphHash = "paragraph_hash"
  case note
  case createdAtMillis = "created_at_millis"
}

public enum SourceField: String, ReaderField {
  case name
  case url
  case kind
  case indexedAtMillis = "indexed_at_millis"
}

public enum SettingsField: String, ReaderField {
  case appTheme = "app_theme"
  case readerTheme = "reader_theme"
  case readingMode = "reading_mode"
  case font
  case textSize = "text_size"
  case lineHeightPercent = "line_height_percent"
  case marginPoints = "margin_points"
  case paragraphSpacingPercent = "paragraph_spacing_percent"
  case firstLineIndent = "first_line_indent"
  case justified
  case hyphenated
  case tapZones = "tap_zones"
  case checksInBackground = "checks_in_background"
  case checksOnWiFiOnly = "checks_on_wifi_only"
  case notifiesNewChapters = "notifies_new_chapters"
  case downloadsAutomatically = "downloads_automatically"
  case automaticDownloadLimitBytes = "automatic_download_limit_bytes"
}

public enum BookField: String, ReaderField {
  case title
  case author
  case language
  case kind
  case direction
  case publicationStatus = "publication_status"
  case revision
  case plannedChapters = "planned_chapters"
  case chapters
  case gallery
  case wiki
}

public enum ChapterField: String, ReaderField {
  case number
  case title
  case sha256
  case words
  case blob
  case byteCount = "byte_count"
  case revision
}

public enum BookImageField: String, ReaderField {
  case chapterID = "chapter_id"
  case blob
  case contentType = "content_type"
  case byteCount = "byte_count"
  case caption
  case position
  case files
}

enum GalleryEntryField: String, ReaderField {
  case kind
  case role
  case name
  case description
  case firstChapter = "first_chapter"
  case pictures
}

enum GalleryPictureField: String, ReaderField {
  case sha256
  case caption
}
