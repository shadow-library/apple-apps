import ShadowSync

extension FolioError.Code {
  public static let versionNotHere: Self = "folio.history.not_on_device"
  public static let versionUnreadable: Self = "folio.history.unreadable"
  public static let versionNewer: Self = "folio.history.newer_format"
  public static let versionTooLarge: Self = "folio.history.too_large"
  public static let versionNameEmpty: Self = "folio.history.name_empty"
  public static let pageBusy: Self = "folio.history.page_busy"
}

extension FolioError {
  static func versionNotHere(_ id: VersionID, _ blob: BlobID, cause: (any Error)? = nil) -> FolioError {
    FolioError(.versionNotHere, "The content of version \(id) is blob \(blob), which this device does not hold.", cause: cause)
  }

  static func versionUnreadable(_ id: VersionID, cause: (any Error)? = nil) -> FolioError {
    FolioError(.versionUnreadable, "The content of version \(id) is not a page snapshot.", cause: cause)
  }

  static func versionNewer(_ id: VersionID, format: Int) -> FolioError {
    FolioError(.versionNewer, "Version \(id) has format \(format), and this build reads up to \(PageSnapshot.format).")
  }

  static func versionTooLarge(bytes: Int) -> FolioError {
    FolioError(.versionTooLarge, "A snapshot of \(bytes) bytes does not fit where it has to be kept.")
  }

  static let versionNameEmpty = FolioError(.versionNameEmpty, "A named version needs a name.")

  static func pageBusy(_ page: PageID) -> FolioError {
    FolioError(.pageBusy, "\(page) kept changing while a version of it was being restored.")
  }
}
