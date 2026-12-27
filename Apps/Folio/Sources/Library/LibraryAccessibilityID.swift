import Foundation

nonisolated enum LibraryAccessibilityID {
  static let sidebarRetry = "folio.library.sidebar.retry"
  static let sidebarWorkspace = "folio.library.sidebar.workspace"
  static let sidebarNew = "folio.library.sidebar.new"
  static let sidebarNewMenu = "folio.library.sidebar.new-menu"
  static let sidebarFirstPage = "folio.library.sidebar.first-page"
  static let sidebarManageTags = "folio.library.sidebar.manage-tags"
  static let sidebarSwipeTrash = "folio.library.sidebar.swipe-trash"
  static let sidebarFavorites = "folio.library.sidebar.favorites"
  static let sidebarTags = "folio.library.sidebar.tags"
  static let favoriteUp = "folio.library.sidebar.favorite-up"
  static let favoriteDown = "folio.library.sidebar.favorite-down"

  static let homeRetry = "folio.library.home.retry"
  static let homeNewPage = "folio.library.home.new-page"
  static let homeNewFromTemplate = "folio.library.home.new-from-template"
  static let homeImport = "folio.library.home.import"

  static let newMenuPage = "folio.library.new-menu.page"
  static let newMenuQuickNote = "folio.library.new-menu.quick-note"
  static let newMenuDatabase = "folio.library.new-menu.database"
  static let newMenuFolder = "folio.library.new-menu.folder"
  static let newMenuTemplate = "folio.library.new-menu.template"
  static let newMenuImport = "folio.library.new-menu.import"

  static let newKind = "folio.library.new.kind"
  static let newTitle = "folio.library.new.title"
  static let newPlace = "folio.library.new.place"
  static let newPlaceDone = "folio.library.new.place-done"
  static let newFromTemplate = "folio.library.new.from-template"
  static let newCancel = "folio.library.new.cancel"
  static let newCreate = "folio.library.new.create"

  static let menuOpen = "folio.library.page-menu.open"
  static let menuNewWindow = "folio.library.page-menu.new-window"
  static let menuNewInside = "folio.library.page-menu.new-inside"
  static let menuNewFolder = "folio.library.page-menu.new-folder"
  static let menuFavorite = "folio.library.page-menu.favorite"
  static let menuRename = "folio.library.page-menu.rename"
  static let menuIcon = "folio.library.page-menu.icon"
  static let menuTags = "folio.library.page-menu.tags"
  static let menuDuplicate = "folio.library.page-menu.duplicate"
  static let menuMove = "folio.library.page-menu.move"
  static let menuUp = "folio.library.page-menu.up"
  static let menuDown = "folio.library.page-menu.down"
  static let menuTemplate = "folio.library.page-menu.template"
  static let menuHistory = "folio.library.page-menu.history"
  static let menuExport = "folio.library.page-menu.export"
  static let menuLock = "folio.library.page-menu.lock"
  static let menuTrash = "folio.library.page-menu.trash"

  static let renameTitle = "folio.library.rename.title"
  static let renameCancel = "folio.library.rename.cancel"
  static let renameConfirm = "folio.library.rename.confirm"

  static let moveRetry = "folio.library.move.retry"
  static let moveCancel = "folio.library.move.cancel"
  static let moveConfirm = "folio.library.move.confirm"

  static let pickerField = "folio.library.picker.field"
  static let pickerClear = "folio.library.picker.clear"

  static let iconRetry = "folio.library.icon.retry"
  static let iconKind = "folio.library.icon.kind"
  static let iconSearch = "folio.library.icon.search"
  static let iconPalette = "folio.library.icon.palette"
  static let iconPhotos = "folio.library.icon.photos"
  static let iconFiles = "folio.library.icon.files"
  static let iconRemove = "folio.library.icon.remove"
  static let iconDone = "folio.library.icon.done"

  static let chipOpen = "folio.library.page-tags.open"
  static let chipColors = "folio.library.page-tags.colors"
  static let chipRemove = "folio.library.page-tags.remove"
  static let tagsAdd = "folio.library.page-tags.add"
  static let tagsField = "folio.library.page-tags.field"
  static let tagsDone = "folio.library.page-tags.done"

  static let tagRetry = "folio.library.tag.retry"
  static let tagActions = "folio.library.tag.actions"
  static let tagGoHome = "folio.library.tag.go-home"
  static let tagSortMenu = "folio.library.tag.sort"
  static let taggedPageRemove = "folio.library.tag.remove-page"

  static let tagMenuRename = "folio.library.tag-menu.rename"
  static let tagMenuColors = "folio.library.tag-menu.colors"
  static let tagMenuMerge = "folio.library.tag-menu.merge"
  static let tagMenuDelete = "folio.library.tag-menu.delete"

  static let renameTagName = "folio.library.tag-edit.name"
  static let renameTagConfirm = "folio.library.tag-edit.rename-confirm"
  static let renameTagCancel = "folio.library.tag-edit.rename-cancel"
  static let mergeTagConfirm = "folio.library.tag-edit.merge-confirm"
  static let mergeTagCancel = "folio.library.tag-edit.merge-cancel"
  static let deleteTagConfirm = "folio.library.tag-edit.delete-confirm"
  static let deleteTagCancel = "folio.library.tag-edit.delete-cancel"

  static let mergeSheetCancel = "folio.library.tag-merge.cancel"
  static let mergeSheetConfirm = "folio.library.tag-merge.confirm"

  static let manageTagsField = "folio.library.tags.field"
  static let manageTagsAdd = "folio.library.tags.add"
  static let manageTagsDone = "folio.library.tags.done"

  static let trashRetry = "folio.library.trash.retry"
  /// The trash has no pages.
  static let trashNothing = "folio.library.trash.nothing"
  static let trashEmpty = "folio.library.trash.empty"
  static let trashEmptyConfirm = "folio.library.trash.empty-confirm"
  static let trashEmptyCancel = "folio.library.trash.empty-cancel"
  static let trashDeleteConfirm = "folio.library.trash.delete-confirm"
  static let trashDeleteCancel = "folio.library.trash.delete-cancel"
  static let trashMenuOpen = "folio.library.trash.menu-open"
  static let trashMenuRestore = "folio.library.trash.menu-restore"
  static let trashMenuDelete = "folio.library.trash.menu-delete"
  static let trashSwipeRestore = "folio.library.trash.swipe-restore"
  static let trashSwipeDelete = "folio.library.trash.swipe-delete"

  static let toastOpen = "folio.library.window.toast-open"
  static let toastUndo = "folio.library.window.toast-undo"
  static let failureOK = "folio.library.window.failure-ok"

  /// `FolioPlace.text` of the places in the sidebar, which flows cannot import.
  static func sidebarPlace(_ place: String) -> String { "folio.library.sidebar.place.row.\(RowKey.make(place))" }
  static func tagMenuColor(_ color: String) -> String { "folio.library.tag-menu.color.row.\(RowKey.make(color))" }
  static func chipColor(_ color: String) -> String { "folio.library.page-tags.color.row.\(RowKey.make(color))" }
  static func tagSort(_ sort: String) -> String { "folio.library.tag.sort.row.\(RowKey.make(sort))" }

  static let fixed: [String] = [
    sidebarRetry, sidebarWorkspace, sidebarNew, sidebarNewMenu, sidebarFirstPage, sidebarManageTags, sidebarSwipeTrash, sidebarFavorites, sidebarTags, favoriteUp, favoriteDown,
    homeRetry,
    homeNewPage,
    homeNewFromTemplate,
    homeImport, newMenuPage, newMenuQuickNote, newMenuDatabase, newMenuFolder, newMenuTemplate, newMenuImport, newKind, newTitle, newPlace, newPlaceDone, newFromTemplate,
    newCancel, newCreate,
    menuOpen,
    menuNewWindow, menuNewInside, menuNewFolder, menuFavorite, menuRename, menuIcon, menuTags, menuDuplicate, menuMove, menuUp, menuDown, menuTemplate, menuHistory,
    menuExport, menuLock, menuTrash, renameTitle, renameCancel, renameConfirm, moveRetry, moveCancel, moveConfirm, pickerField, pickerClear, iconRetry, iconKind, iconSearch,
    iconPalette,
    iconPhotos, iconFiles, iconRemove, iconDone, chipOpen, chipColors, chipRemove, tagsAdd, tagsField, tagsDone, tagRetry, tagActions, tagGoHome, tagSortMenu,
    taggedPageRemove, tagMenuRename, tagMenuColors, tagMenuMerge, tagMenuDelete, renameTagName, renameTagConfirm, renameTagCancel, mergeTagConfirm, mergeTagCancel,
    deleteTagConfirm, deleteTagCancel, mergeSheetCancel, mergeSheetConfirm, manageTagsField, manageTagsAdd, manageTagsDone, trashRetry, trashNothing, trashEmpty,
    trashEmptyConfirm, trashEmptyCancel, trashDeleteConfirm, trashDeleteCancel, trashMenuOpen, trashMenuRestore, trashMenuDelete, trashSwipeRestore, trashSwipeDelete, toastOpen,
    toastUndo, failureOK,
  ]
}
