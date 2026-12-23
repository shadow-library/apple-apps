public enum ImportText: Sendable, Equatable {
  case title
  case author
  case language
  case summary
  case tag
  case caption
  case galleryName
  case galleryDescription
  case chapterTitle(number: Int)
}

/// The app may pass tighter limits; the whole package is held in memory while it is checked and imported.
public struct ImportLimits: Sendable, Equatable {
  #if os(iOS)
    public static let standard = ImportLimits(archiveBytes: 128 * 1024 * 1024, totalBytes: 128 * 1024 * 1024)
  #else
    public static let standard = ImportLimits()
  #endif

  public var archiveBytes: Int
  public var entries: Int
  public var totalBytes: Int
  public var manifestBytes: Int
  public var chapterBytes: Int
  public var imageBytes: Int
  public var images: Int
  public var tags: Int

  public init(
    archiveBytes: Int = 256 * 1024 * 1024, entries: Int = 20_000, totalBytes: Int = 256 * 1024 * 1024, manifestBytes: Int = 4 * 1024 * 1024,
    chapterBytes: Int = 2 * 1024 * 1024, imageBytes: Int = 16 * 1024 * 1024, images: Int = 2_000, tags: Int = 64
  ) {
    self.archiveBytes = archiveBytes
    self.entries = entries
    self.totalBytes = totalBytes
    self.manifestBytes = manifestBytes
    self.chapterBytes = chapterBytes
    self.imageBytes = imageBytes
    self.images = images
    self.tags = tags
  }

  func characters(of text: ImportText) -> Int {
    switch text {
    case .title, .chapterTitle: 1_000
    case .author: 500
    case .language: 35
    case .summary: 20_000
    case .tag: 100
    case .caption: 2_000
    case .galleryName: 500
    case .galleryDescription: 4_000
    }
  }
}
