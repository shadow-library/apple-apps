import Foundation

nonisolated enum LibraryAccessibilityID {
  static let filter = "reader.library.grid.filter"
  static let viewMenu = "reader.library.grid.view-menu"
  static let importNovel = "reader.library.grid.import"
  static let manageShelves = "reader.library.grid.manage-shelves"
  static let storage = "reader.library.grid.storage"
  static let updates = "reader.library.grid.updates"
  static let loading = "reader.library.grid.loading"
  static let failed = "reader.library.grid.failed"
  static let retry = "reader.library.grid.retry"
  static let emptyLibrary = "reader.library.grid.empty"
  static let emptyImport = "reader.library.grid.empty-import"
  static let emptyBrowse = "reader.library.grid.empty-browse"
  static let emptyFilter = "reader.library.grid.empty-filter"
  static let noMatches = "reader.library.grid.no-matches"
  static let clearSearch = "reader.library.grid.clear-search"
  static let alertOK = "reader.library.alert.ok"

  static let optionsClose = "reader.library.options.close"
  static let optionsDetails = "reader.library.options.details"
  static let optionsFinish = "reader.library.options.finish"
  static let optionsReading = "reader.library.options.reading"
  static let optionsFollow = "reader.library.options.follow"
  static let optionsShelves = "reader.library.options.shelves"
  static let optionsManageShelves = "reader.library.options.manage-shelves"
  static let optionsRemoveDownload = "reader.library.options.remove-download"
  static let optionsRemove = "reader.library.options.remove"

  static let menuDetails = "reader.library.item-menu.details"
  static let menuFinish = "reader.library.item-menu.finish"
  static let menuReading = "reader.library.item-menu.reading"
  static let menuShelves = "reader.library.item-menu.shelves"
  static let menuRemove = "reader.library.item-menu.remove"
  static let menuRemoveDownload = "reader.library.item-menu.remove-download"
  static let removeConfirm = "reader.library.remove.confirm"
  static let removeCancel = "reader.library.remove.cancel"
  static let removeDownloadConfirm = "reader.library.remove-download.confirm"
  static let removeDownloadCancel = "reader.library.remove-download.cancel"

  static let shelvesAll = "reader.library.shelves.all"
  static let shelvesDone = "reader.library.manage-shelves.done"
  static let shelvesName = "reader.library.manage-shelves.name"
  static let shelvesAdd = "reader.library.manage-shelves.add"
  static let shelvesTaken = "reader.library.manage-shelves.taken"
  static let shelvesEmpty = "reader.library.manage-shelves.empty"
  static let renameName = "reader.library.rename-shelf.name"
  static let renameConfirm = "reader.library.rename-shelf.confirm"
  static let renameCancel = "reader.library.rename-shelf.cancel"
  static let deleteShelfConfirm = "reader.library.delete-shelf.confirm"
  static let deleteShelfCancel = "reader.library.delete-shelf.cancel"

  static let welcomeTitle = "reader.library.welcome.title"
  static let welcomeStart = "reader.library.welcome.start"
  static let welcomeICloud = "reader.library.welcome.icloud"
  static let welcomeDevice = "reader.library.welcome.device"
  static let welcomeContinue = "reader.library.welcome.continue"

  static let novelContinue = "reader.library.novel.continue"
  static let novelStart = "reader.library.novel.start"
  static let novelSection = "reader.library.novel.section"
  static let novelMissing = "reader.library.novel.missing"
  static let novelLoading = "reader.library.novel.loading"
  static let novelPublication = "reader.library.novel.publication"
  static let novelStatus = "reader.library.novel.status"
  static let novelFollow = "reader.library.novel.follow"
  static let novelMenu = "reader.library.novel.menu"
  static let novelClearRating = "reader.library.novel.clear-rating"
  static let novelNoChapters = "reader.library.novel.no-chapters"
  static let novelNoImages = "reader.library.novel.no-images"
  static let novelNoBookmarks = "reader.library.novel.no-bookmarks"
  static let novelContentFailed = "reader.library.novel.content-failed"

  static let galleryShowLater = "reader.library.gallery.show-later"
  static let galleryDescription = "reader.library.gallery.description"
  static let galleryClose = "reader.library.gallery.close"
  static let wikiSearch = "reader.library.wiki.search"
  static let wikiEmpty = "reader.library.wiki.empty"

  static let removeBookmarkConfirm = "reader.library.remove-bookmark.confirm"
  static let removeBookmarkCancel = "reader.library.remove-bookmark.cancel"

  static let ghostDownloadHeading = "reader.library.ghost.heading"
  static let ghostImport = "reader.library.ghost.import"
  static let ghostFetching = "reader.library.ghost.fetching"

  static let gridRowBase = "reader.library.grid.novel"
  static let listRowBase = "reader.library.list.novel"
  static let optionsBase = "reader.library.grid.options"
  static let optionsShelfBase = "reader.library.options.shelf"
  static let menuShelfBase = "reader.library.item-menu.shelf"
  static let shelfChipBase = "reader.library.shelves.shelf"
  static let manageShelfBase = "reader.library.manage-shelves.shelf"
  static let renameShelfBase = "reader.library.manage-shelves.rename"
  static let deleteShelfBase = "reader.library.manage-shelves.delete"
  static let sortOptionBase = "reader.library.grid.sort"
  static let layoutOptionBase = "reader.library.grid.layout"
  static let chapterRowBase = "reader.library.novel.chapter"
  static let ratingBase = "reader.library.novel.rating"
  static let novelShelfBase = "reader.library.novel.shelf"
  static let imageRowBase = "reader.library.novel.image"
  static let galleryRowBase = "reader.library.gallery.entry"
  static let wikiRowBase = "reader.library.wiki.entry"
  static let galleryPictureBase = "reader.library.gallery.picture"
  static let bookmarkRowBase = "reader.library.novel.bookmark"
  static let offerRowBase = "reader.library.ghost.offer"
  static let removeBookmarkBase = "reader.library.novel.remove-bookmark"

  static func gridRow(novel: String) -> String { "\(gridRowBase).row.\(RowKey.make(novel))" }
  static func listRow(novel: String) -> String { "\(listRowBase).row.\(RowKey.make(novel))" }
  static func options(novel: String) -> String { "\(optionsBase).row.\(RowKey.make(novel))" }
  static func optionsShelf(_ shelf: UUID) -> String { "\(optionsShelfBase).row.\(RowKey.make(shelf))" }
  static func menuShelf(_ shelf: UUID) -> String { "\(menuShelfBase).row.\(RowKey.make(shelf))" }
  static func shelfChip(_ shelf: UUID) -> String { "\(shelfChipBase).row.\(RowKey.make(shelf))" }
  static func manageShelf(_ shelf: UUID) -> String { "\(manageShelfBase).row.\(RowKey.make(shelf))" }
  static func renameShelf(_ shelf: UUID) -> String { "\(renameShelfBase).row.\(RowKey.make(shelf))" }
  static func deleteShelf(_ shelf: UUID) -> String { "\(deleteShelfBase).row.\(RowKey.make(shelf))" }
  static func sortOption(key: String) -> String { "\(sortOptionBase).row.\(key)" }
  static func layoutOption(key: String) -> String { "\(layoutOptionBase).row.\(key)" }
  static func chapterRow(chapter: String) -> String { "\(chapterRowBase).row.\(RowKey.make(chapter))" }
  static func rating(_ stars: Int) -> String { "\(ratingBase).row.\(stars)" }
  static func novelShelf(_ shelf: UUID) -> String { "\(novelShelfBase).row.\(RowKey.make(shelf))" }
  static func imageRow(_ key: String) -> String { "\(imageRowBase).row.\(RowKey.make(key))" }
  static func galleryRow(_ entry: Int) -> String { "\(galleryRowBase).row.\(entry)" }
  static func wikiRow(_ entry: String) -> String { "\(wikiRowBase).row.\(entry)" }
  static func galleryPictureRow(_ index: Int) -> String { "\(galleryPictureBase).row.\(index)" }
  static func bookmarkRow(_ bookmark: UUID) -> String { "\(bookmarkRowBase).row.\(RowKey.make(bookmark))" }
  static func removeBookmarkRow(_ bookmark: UUID) -> String { "\(removeBookmarkBase).row.\(RowKey.make(bookmark))" }
  static func offerRow(_ offer: String) -> String { "\(offerRowBase).row.\(RowKey.make(offer))" }

  static let fixed: [String] = [
    filter,
    viewMenu,
    importNovel,
    manageShelves,
    storage,
    updates,
    loading,
    failed,
    retry,
    emptyLibrary,
    emptyImport,
    emptyBrowse,
    emptyFilter,
    noMatches,
    clearSearch,
    alertOK,
    optionsClose,
    optionsDetails,
    optionsFinish,
    optionsReading,
    optionsFollow,
    optionsShelves,
    optionsManageShelves,
    optionsRemoveDownload,
    optionsRemove,
    menuDetails,
    menuFinish,
    menuReading,
    menuShelves,
    menuRemove,
    menuRemoveDownload,
    removeConfirm,
    removeCancel,
    removeDownloadConfirm,
    removeDownloadCancel,
    shelvesAll,
    shelvesDone,
    shelvesName,
    shelvesAdd,
    shelvesTaken,
    shelvesEmpty,
    renameName,
    renameConfirm,
    renameCancel,
    deleteShelfConfirm,
    deleteShelfCancel,
    welcomeTitle,
    welcomeStart,
    welcomeICloud,
    welcomeDevice,
    welcomeContinue,
    novelContinue,
    novelStart,
    novelSection,
    novelMissing,
    novelLoading,
    novelPublication,
    novelStatus,
    novelFollow,
    novelMenu,
    novelClearRating,
    novelNoChapters,
    novelNoImages,
    novelNoBookmarks,
    novelContentFailed,
    galleryShowLater,
    galleryDescription,
    galleryClose,
    wikiSearch,
    wikiEmpty,
    removeBookmarkConfirm,
    removeBookmarkCancel,
    ghostDownloadHeading,
    ghostImport,
    ghostFetching,
  ]
}
