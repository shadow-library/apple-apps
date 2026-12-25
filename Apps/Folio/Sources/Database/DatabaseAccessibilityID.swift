import Foundation

nonisolated enum DatabaseAccessibilityID {
  static let addView = "folio.database.views.add"
  static let barFilter = "folio.database.bar.filter"
  static let barGroup = "folio.database.bar.group"
  static let barOptions = "folio.database.bar.options"
  static let barProperties = "folio.database.bar.properties"
  static let barSearch = "folio.database.bar.search"
  static let barSort = "folio.database.bar.sort"
  static let barViews = "folio.database.bar.views"
  static let cellCheck = "folio.database.cell.check"
  static let cellCheckDone = "folio.database.cell.checkdone"
  static let cellClear = "folio.database.cell.clear"
  static let cellDateDone = "folio.database.cell.datedone"
  static let cellExpand = "folio.database.cell.expand"
  static let cellFileDown = "folio.database.cell.filedown"
  static let cellFileRemove = "folio.database.cell.fileremove"
  static let cellFileUp = "folio.database.cell.fileup"
  static let cellFilesChoose = "folio.database.cell.fileschoose"
  static let cellFilesDone = "folio.database.cell.filesdone"
  static let cellFilesPhotos = "folio.database.cell.filesphotos"
  static let cellLink = "folio.database.cell.link"
  static let cellLongText = "folio.database.cell.longtext"
  static let cellOptionsDone = "folio.database.cell.optionsdone"
  static let cellRelationDone = "folio.database.cell.relationdone"
  static let cellReplace = "folio.database.cell.replace"
  static let cellReplaceCancel = "folio.database.cell.replacecancel"
  static let cellTagsDone = "folio.database.cell.tagsdone"
  static let cellText = "folio.database.cell.text"
  static let cellTextDone = "folio.database.cell.textdone"
  static let cellUncheck = "folio.database.cell.uncheck"
  static let chipNewer = "folio.database.chip.newer"
  static let chipRemoveSort = "folio.database.chip.removesort"
  static let chipSort = "folio.database.chip.sort"
  static let choiceCreate = "folio.database.choice.create"
  static let choiceSearch = "folio.database.choice.search"
  static let deletedEmpty = "folio.database.deleted.empty"
  static let deletedFailed = "folio.database.deleted.failed"
  static let deletedTryAgain = "folio.database.deleted.tryagain"
  static let failed = "folio.database.screen.failed"
  static let failureOK = "folio.database.screen.failureok"
  static let filterAddGroup = "folio.database.filter.addgroup"
  static let filterDown = "folio.database.filter.down"
  static let filterDuplicate = "folio.database.filter.duplicate"
  static let filterExactDay = "folio.database.filter.exactday"
  static let filterKeep = "folio.database.filter.keep"
  static let filterRemove = "folio.database.filter.remove"
  static let filterUp = "folio.database.filter.up"
  static let formulaHelp = "folio.database.formula.help"
  static let formulaHelpSearch = "folio.database.formula.helpsearch"
  static let formulaNextRow = "folio.database.formula.nextrow"
  static let formulaPreviousRow = "folio.database.formula.previousrow"
  static let formulaSave = "folio.database.formula.save"
  static let formulaText = "folio.database.formula.text"
  static let gone = "folio.database.screen.gone"
  static let groupAll = "folio.database.group.all"
  static let groupField = "folio.database.group.field"
  static let groupGranularity = "folio.database.group.granularity"
  static let groupHidesEmpty = "folio.database.group.hidesempty"
  static let groupStatusParts = "folio.database.group.statusparts"
  static let kitHide = "folio.database.kit.hide"
  static let layoutCardSize = "folio.database.layout.cardsize"
  static let layoutDate = "folio.database.layout.date"
  static let layoutEnd = "folio.database.layout.end"
  static let layoutFits = "folio.database.layout.fits"
  static let layoutPreview = "folio.database.layout.preview"
  static let layoutScale = "folio.database.layout.scale"
  static let layoutSharedLines = "folio.database.layout.sharedlines"
  static let layoutWeekStart = "folio.database.layout.weekstart"
  static let layoutWraps = "folio.database.layout.wraps"
  static let mergeCancel = "folio.database.merge.cancel"
  static let mergeConfirm = "folio.database.merge.confirm"
  static let newEmpty = "folio.database.new.empty"
  static let newMenu = "folio.database.new.menu"
  static let newPropertyName = "folio.database.new.propertyname"
  static let newRow = "folio.database.new.row"
  static let newTemplates = "folio.database.new.templates"
  static let numberCurrency = "folio.database.number.currency"
  static let numberDecimals = "folio.database.number.decimals"
  static let numberStyle = "folio.database.number.style"
  static let openAsPage = "folio.database.screen.openaspage"
  static let openHidden = "folio.database.screen.openhidden"
  static let optionDelete = "folio.database.option.delete"
  static let optionDown = "folio.database.option.down"
  static let optionGroup = "folio.database.option.group"
  static let optionMenuDelete = "folio.database.option.menudelete"
  static let optionMerge = "folio.database.option.merge"
  static let optionName = "folio.database.option.name"
  static let optionUp = "folio.database.option.up"
  static let optionsDeleteView = "folio.database.viewoptions.deleteview"
  static let optionsDeleted = "folio.database.viewoptions.deleted"
  static let optionsDuplicateView = "folio.database.viewoptions.duplicateview"
  static let optionsFilter = "folio.database.viewoptions.filter"
  static let optionsGroup = "folio.database.viewoptions.group"
  static let optionsIcon = "folio.database.viewoptions.icon"
  static let optionsLayout = "folio.database.viewoptions.layout"
  static let optionsLock = "folio.database.viewoptions.lock"
  static let optionsProperties = "folio.database.viewoptions.properties"
  static let optionsSort = "folio.database.viewoptions.sort"
  static let optionsTemplates = "folio.database.viewoptions.templates"
  static let panelBack = "folio.database.panel.back"
  static let panelDone = "folio.database.panel.done"
  static let propertiesAll = "folio.database.properties.all"
  static let propertyCalculation = "folio.database.property.calculation"
  static let propertyDelete = "folio.database.property.delete"
  static let propertyDeleteBoth = "folio.database.property.deleteboth"
  static let propertyDeleteCancel = "folio.database.property.deletecancel"
  static let propertyDeleteOne = "folio.database.property.deleteone"
  static let propertyDown = "folio.database.property.down"
  static let propertyDuplicate = "folio.database.property.duplicate"
  static let propertyFormula = "folio.database.property.formula"
  static let propertyName = "folio.database.property.name"
  static let propertyNew = "folio.database.property.new"
  static let propertyOptions = "folio.database.property.options"
  static let propertyShown = "folio.database.property.shown"
  static let propertyTime = "folio.database.property.time"
  static let propertyType = "folio.database.property.type"
  static let propertyUp = "folio.database.property.up"
  static let propertyWidth = "folio.database.property.width"
  static let relationDatabase = "folio.database.relation.database"
  static let relationOne = "folio.database.relation.one"
  static let relationSeparate = "folio.database.relation.separate"
  static let relationTwoWay = "folio.database.relation.twoway"
  static let renameCancel = "folio.database.rename.cancel"
  static let renameConfirm = "folio.database.rename.confirm"
  static let renameField = "folio.database.rename.field"
  static let rollupField = "folio.database.rollup.field"
  static let rollupFunction = "folio.database.rollup.function"
  static let rollupRelation = "folio.database.rollup.relation"
  static let rowCopy = "folio.database.row.copy"
  static let rowDuplicate = "folio.database.row.duplicate"
  static let rowExport = "folio.database.row.export"
  static let rowMove = "folio.database.row.move"
  static let rowOpen = "folio.database.row.open"
  static let rowOpenWindow = "folio.database.row.openwindow"
  static let rowPanel = "folio.database.rowpanel.list"
  static let rowPanelAdd = "folio.database.rowpanel.add"
  static let rowPanelClear = "folio.database.rowpanel.clear"
  static let rowPanelDown = "folio.database.rowpanel.down"
  static let rowPanelEdit = "folio.database.rowpanel.edit"
  static let rowPanelFailed = "folio.database.rowpanel.failed"
  static let rowPanelHidden = "folio.database.rowpanel.hidden"
  static let rowPanelUp = "folio.database.rowpanel.up"
  static let rowTrash = "folio.database.row.trash"
  static let screen = "folio.database.screen.main"
  static let searchDone = "folio.database.search.done"
  static let searchField = "folio.database.search.field"
  static let selection = "folio.database.selection.bar"
  static let selectionAll = "folio.database.selection.all"
  static let selectionCancel = "folio.database.selection.cancel"
  static let selectionClear = "folio.database.selection.clear"
  static let selectionCopy = "folio.database.selection.copy"
  static let selectionDuplicate = "folio.database.selection.duplicate"
  static let selectionExport = "folio.database.selection.export"
  static let selectionMore = "folio.database.selection.more"
  static let selectionMove = "folio.database.selection.move"
  static let selectionSet = "folio.database.selection.set"
  static let selectionTrash = "folio.database.selection.trash"
  static let showMore = "folio.database.screen.showmore"
  static let sortAdd = "folio.database.sort.add"
  static let sortDown = "folio.database.sort.down"
  static let sortRemove = "folio.database.sort.remove"
  static let sortUp = "folio.database.sort.up"
  static let templateDefault = "folio.database.template.default"
  static let templateNew = "folio.database.template.new"
  static let tryAgain = "folio.database.screen.tryagain"
  static let typeCancel = "folio.database.type.cancel"
  static let typeMakeOptions = "folio.database.type.makeoptions"
  static let typeOnly = "folio.database.type.only"
  static let undo = "folio.database.screen.undo"
  static let unlock = "folio.database.panel.unlock"
  static let viewDelete = "folio.database.view.delete"
  static let viewDuplicate = "folio.database.view.duplicate"
  static let viewIcon = "folio.database.view.icon"
  static let viewLayout = "folio.database.view.layout"
  static let viewLeft = "folio.database.view.left"
  static let viewName = "folio.database.view.name"
  static let viewRename = "folio.database.view.rename"
  static let viewRight = "folio.database.view.right"

  static func addLayout(_ key: String) -> String { "folio.database.views.addlayout.row.\(key)" }
  static func cellFile(_ key: String) -> String { "folio.database.cell.file.row.\(key)" }
  static func cellFileMenu(_ key: String) -> String { "folio.database.cell.filemenu.row.\(key)" }
  static func cellPage(_ key: String) -> String { "folio.database.cell.page.row.\(key)" }
  static func chipFilter(_ key: String) -> String { "folio.database.chip.filter.row.\(key)" }
  static func chipRemoveFilter(_ key: String) -> String { "folio.database.chip.removefilter.row.\(key)" }
  static func chipRemoveTrial(_ key: String) -> String { "folio.database.chip.removetrial.row.\(key)" }
  static func chipTrial(_ key: String) -> String { "folio.database.chip.trial.row.\(key)" }
  static func choice(_ key: String) -> String { "folio.database.choices.row.\(key)" }
  static func deletedRestore(_ key: String) -> String { "folio.database.deleted.restore.row.\(key)" }
  static func filterAdd(_ key: String) -> String { "folio.database.filter.add.row.\(key)" }
  static func filterChoose(_ key: String) -> String { "folio.database.filter.choose.row.\(key)" }
  static func filterClear(_ key: String) -> String { "folio.database.filter.clear.row.\(key)" }
  static func filterComparison(_ key: String) -> String { "folio.database.filter.comparison.row.\(key)" }
  static func filterComparisonMenu(_ key: String) -> String { "folio.database.filter.comparisonmenu.row.\(key)" }
  static func filterDate(_ key: String) -> String { "folio.database.filter.date.row.\(key)" }
  static func filterDay(_ key: String) -> String { "folio.database.filter.day.row.\(key)" }
  static func filterDayMenu(_ key: String) -> String { "folio.database.filter.daymenu.row.\(key)" }
  static func filterField(_ key: String) -> String { "folio.database.filter.field.row.\(key)" }
  static func filterFieldMenu(_ key: String) -> String { "folio.database.filter.fieldmenu.row.\(key)" }
  static func filterFlag(_ key: String) -> String { "folio.database.filter.flag.row.\(key)" }
  static func filterMatching(_ key: String) -> String { "folio.database.filter.matching.row.\(key)" }
  static func filterMore(_ key: String) -> String { "folio.database.filter.more.row.\(key)" }
  static func filterRemoveGroup(_ key: String) -> String { "folio.database.filter.removegroup.row.\(key)" }
  static func filterRemoveKept(_ key: String) -> String { "folio.database.filter.removekept.row.\(key)" }
  static func filterSpan(_ key: String) -> String { "folio.database.filter.span.row.\(key)" }
  static func filterSpanMenu(_ key: String) -> String { "folio.database.filter.spanmenu.row.\(key)" }
  static func filterText(_ key: String) -> String { "folio.database.filter.text.row.\(key)" }
  static func formulaIssue(_ key: String) -> String { "folio.database.formula.issue.row.\(key)" }
  static func formulaSuggestion(_ key: String) -> String { "folio.database.formula.suggestion.row.\(key)" }
  static func groupVisible(_ key: String) -> String { "folio.database.group.visible.row.\(key)" }
  static func kit(_ key: String) -> String { "folio.database.kit.row.\(key)" }
  static func layoutChoice(_ key: String) -> String { "folio.database.layout.choice.row.\(key)" }
  static func newFromTemplate(_ key: String) -> String { "folio.database.new.fromtemplate.row.\(key)" }
  static func option(_ key: String) -> String { "folio.database.options.row.\(key)" }
  static func optionMenu(_ key: String) -> String { "folio.database.option.menu.row.\(key)" }
  static func optionNew(_ key: String) -> String { "folio.database.option.new.row.\(key)" }
  static func property(_ key: String) -> String { "folio.database.properties.row.\(key)" }
  static func propertyMenu(_ key: String) -> String { "folio.database.property.menu.row.\(key)" }
  static func propertyVisible(_ key: String) -> String { "folio.database.property.visible.row.\(key)" }
  static func rowPanelMenu(_ key: String) -> String { "folio.database.rowpanel.menu.row.\(key)" }
  static func rowPanelValue(_ key: String) -> String { "folio.database.rowpanel.value.row.\(key)" }
  static func selectionField(_ key: String) -> String { "folio.database.selection.field.row.\(key)" }
  static func sortDirection(_ key: String) -> String { "folio.database.sort.direction.row.\(key)" }
  static func sortField(_ key: String) -> String { "folio.database.sort.field.row.\(key)" }
  static func sortMenu(_ key: String) -> String { "folio.database.sort.menu.row.\(key)" }
  static func template(_ key: String) -> String { "folio.database.templates.row.\(key)" }
  static func type(_ key: String) -> String { "folio.database.types.row.\(RowKey.name(key))" }
  static func view(_ key: String) -> String { "folio.database.views.row.\(key)" }
  static func viewMenu(_ key: String) -> String { "folio.database.view.menu.row.\(key)" }

  static let fixed: [String] = [
    addView, barFilter, barGroup, barOptions, barProperties, barSearch, barSort, barViews, cellCheck, cellCheckDone, cellClear, cellDateDone, cellExpand, cellFileDown,
    cellFileRemove, cellFileUp, cellFilesChoose, cellFilesDone, cellFilesPhotos, cellLink, cellLongText, cellOptionsDone, cellRelationDone, cellReplace, cellReplaceCancel,
    cellTagsDone, cellText, cellTextDone, cellUncheck, chipNewer, chipRemoveSort, chipSort, choiceCreate, choiceSearch, deletedEmpty, deletedFailed, deletedTryAgain,
    failed, failureOK, filterAddGroup, filterDown, filterDuplicate, filterExactDay, filterKeep, filterRemove, filterUp, formulaHelp, formulaHelpSearch, formulaNextRow,
    formulaPreviousRow, formulaSave, formulaText, gone, groupAll, groupField, groupGranularity, groupHidesEmpty, groupStatusParts, kitHide, layoutCardSize, layoutDate,
    layoutEnd, layoutFits, layoutPreview, layoutScale, layoutSharedLines, layoutWeekStart, layoutWraps, mergeCancel, mergeConfirm, newEmpty, newMenu, newPropertyName,
    newRow, newTemplates, numberCurrency, numberDecimals, numberStyle, openAsPage, openHidden, optionDelete, optionDown, optionGroup, optionMenuDelete, optionMerge,
    optionName, optionUp, optionsDeleteView, optionsDeleted, optionsDuplicateView, optionsFilter, optionsGroup, optionsIcon, optionsLayout, optionsLock, optionsProperties,
    optionsSort, optionsTemplates, panelBack, panelDone, propertiesAll, propertyCalculation, propertyDelete, propertyDeleteBoth, propertyDeleteCancel, propertyDeleteOne,
    propertyDown, propertyDuplicate, propertyFormula, propertyName, propertyNew, propertyOptions, propertyShown, propertyTime, propertyType, propertyUp, propertyWidth,
    relationDatabase, relationOne, relationSeparate, relationTwoWay, renameCancel, renameConfirm, renameField, rollupField, rollupFunction, rollupRelation, rowCopy,
    rowDuplicate, rowExport, rowMove, rowOpen, rowOpenWindow, rowPanel, rowPanelAdd, rowPanelClear, rowPanelDown, rowPanelEdit, rowPanelFailed, rowPanelHidden, rowPanelUp,
    rowTrash, screen, searchDone, searchField, selection, selectionAll, selectionCancel, selectionClear, selectionCopy, selectionDuplicate, selectionExport, selectionMore,
    selectionMove, selectionSet, selectionTrash, showMore, sortAdd, sortDown, sortRemove, sortUp, templateDefault, templateNew, tryAgain, typeCancel, typeMakeOptions,
    typeOnly, undo, unlock, viewDelete, viewDuplicate, viewIcon, viewLayout, viewLeft, viewName, viewRename, viewRight,
  ]
}
