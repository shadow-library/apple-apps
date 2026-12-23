import ShadowCore

public enum ImportBound: Sendable, Equatable {
  case archive
  case total
  case manifest
  case chapter(number: Int)
  case image
  case images
  case tags
}

public enum ReaderImportError: ShadowError, Equatable {
  case notAReadingCopy
  case newerThanThisApp(version: Int)
  case projectArchiveRefused
  case missingChapter(number: Int)
  case hashMismatch(chapter: Int)
  case tooLarge(ImportBound)
  case unreadable(String)
  case unsafeEntry(String)
  case textTooLong(ImportText)

  public var code: String {
    switch self {
    case .notAReadingCopy: "reader_import.not_a_reading_copy"
    case .newerThanThisApp: "reader_import.newer_than_this_app"
    case .projectArchiveRefused: "reader_import.project_archive_refused"
    case .missingChapter: "reader_import.missing_chapter"
    case .hashMismatch: "reader_import.hash_mismatch"
    case .tooLarge: "reader_import.too_large"
    case .unreadable: "reader_import.unreadable"
    case .unsafeEntry: "reader_import.unsafe_entry"
    case .textTooLong: "reader_import.text_too_long"
    }
  }

  public var errorDescription: String? {
    switch self {
    case .notAReadingCopy: "The file is not a reading copy of a novel."
    case .newerThanThisApp(let version): "The reading copy is version \(version), newer than this app reads."
    case .projectArchiveRefused:
      "The file is a Novel Forge project archive, which holds the author’s notes and story secrets; only a reading copy (.shadownovel) can be read."
    case .missingChapter(let number): "Chapter \(number) is listed but not in the file."
    case .hashMismatch(let number): "Chapter \(number) does not match the checksum the file records."
    case .tooLarge(let bound):
      switch bound {
      case .archive: "The file is larger, or holds more entries, than a reading copy may."
      case .total: "The file unpacks to more than a reading copy may."
      case .manifest: "The file’s manifest is larger than a reading copy’s may be."
      case .chapter(let number): "Chapter \(number) is larger than a chapter may be."
      case .image: "An image is larger than an image may be."
      case .images: "The file lists more images than a reading copy may."
      case .tags: "The file lists more tags than a reading copy may."
      }
    case .unreadable(let reason): "The reading copy cannot be read: \(reason)."
    case .unsafeEntry(let name): "The file holds an entry that cannot be read safely: \(name)."
    case .textTooLong(let text):
      switch text {
      case .title: "The novel’s title is longer than a title may be."
      case .author: "The author’s name is longer than a name may be."
      case .language: "The novel’s language is longer than a language tag may be."
      case .summary: "The novel’s description is longer than a description may be."
      case .tag: "A tag is longer than a tag may be."
      case .caption: "An image caption is longer than a caption may be."
      case .galleryName: "A reference image’s name is longer than a name may be."
      case .galleryDescription: "A reference image’s description is longer than a description may be."
      case .chapterTitle(let number): "Chapter \(number)’s title is longer than a title may be."
      }
    }
  }
}
