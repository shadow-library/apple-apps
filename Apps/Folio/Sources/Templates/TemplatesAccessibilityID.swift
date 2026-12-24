import Foundation

nonisolated enum TemplatesAccessibilityID {
  static let undo = "folio.templates.toast.undo"
  static let toastOpen = "folio.templates.toast.open"
  static let preview = "folio.templates.preview.page"

  static let listNew = "folio.templates.list.new"
  static let listNewPage = "folio.templates.list.new-page"
  static let listNewDatabase = "folio.templates.list.new-database"
  static let listNewBlock = "folio.templates.list.new-block"
  static let listMore = "folio.templates.list.more"
  static let listDeleted = "folio.templates.list.deleted"
  static let listFailed = "folio.templates.list.failed"
  static let listTryAgain = "folio.templates.list.try-again"
  static let listNoResults = "folio.templates.list.no-results"
  static let listEmptyNew = "folio.templates.list.empty-new"
  static let cardUse = "folio.templates.card.use"
  static let cardEdit = "folio.templates.card.edit"
  static let cardDuplicate = "folio.templates.card.duplicate"
  static let cardEarlier = "folio.templates.card.earlier"
  static let cardLater = "folio.templates.card.later"
  static let cardDelete = "folio.templates.card.delete"
  static let cardDeleteConfirm = "folio.templates.card.delete-confirm"
  static let cardDeleteCancel = "folio.templates.card.delete-cancel"
  static let galleryClose = "folio.templates.gallery.close"
  static let galleryConfirm = "folio.templates.gallery.confirm"
  static let galleryRepeats = "folio.templates.gallery.repeats"
  static let repeatingAdd = "folio.templates.repeating.add"
  static let repeatingCancel = "folio.templates.repeating.cancel"

  static let deletedDone = "folio.templates.deleted.done"
  static let deletedEmpty = "folio.templates.deleted.empty"
  static let deletedFailed = "folio.templates.deleted.failed"
  static let deletedFailure = "folio.templates.deleted.failure"
  static let deletedTryAgain = "folio.templates.deleted.try-again"
  static let deletedConfirm = "folio.templates.deleted.confirm"
  static let deletedCancel = "folio.templates.deleted.cancel"

  static let pickerCancel = "folio.templates.picker.cancel"
  static let pickerCreate = "folio.templates.picker.create"
  static let pickerDiscard = "folio.templates.picker.discard"
  static let pickerKeepEditing = "folio.templates.picker.keep-editing"
  static let pickerSearch = "folio.templates.picker.search"
  static let pickerBack = "folio.templates.picker.back"
  static let pickerNoResults = "folio.templates.picker.no-results"
  static let pickerNothingChosen = "folio.templates.picker.nothing-chosen"
  static let pickerFailed = "folio.templates.picker.failed"
  static let pickerFailure = "folio.templates.picker.failure"
  static let pickerTryAgain = "folio.templates.picker.try-again"
  static let pickerListTryAgain = "folio.templates.picker.list-try-again"
  static let pickerRepeats = "folio.templates.picker.repeats"
  static let pickerInsertAs = "folio.templates.picker.insert-as"
  static let pickerCopy = "folio.templates.picker.copy"
  static let pickerSynced = "folio.templates.picker.synced"
  static let pickerTitle = "folio.templates.picker.title"
  static let pickerPlace = "folio.templates.picker.place"
  static let placeCancel = "folio.templates.place.cancel"
  static let placeChoose = "folio.templates.place.choose"

  static let editorMode = "folio.templates.editor.mode"
  static let editorContent = "folio.templates.editor.content"
  static let editorSetup = "folio.templates.editor.setup"
  static let editorPreview = "folio.templates.editor.preview"
  static let editorPanel = "folio.templates.editor.panel"
  static let editorMore = "folio.templates.editor.more"
  static let editorUse = "folio.templates.editor.use"
  static let editorDuplicate = "folio.templates.editor.duplicate"
  static let editorDelete = "folio.templates.editor.delete"
  static let editorDeleteConfirm = "folio.templates.editor.delete-confirm"
  static let editorDeleteCancel = "folio.templates.editor.delete-cancel"
  static let editorFailed = "folio.templates.editor.failed"
  static let editorTryAgain = "folio.templates.editor.try-again"
  static let editorWaiting = "folio.templates.editor.waiting"
  static let editorGone = "folio.templates.editor.gone"
  static let editorRestore = "folio.templates.editor.restore"
  static let editorAllTemplates = "folio.templates.editor.all-templates"

  static let setupIcon = "folio.templates.setup.icon"
  static let setupName = "folio.templates.setup.name"
  static let setupSummary = "folio.templates.setup.summary"
  static let setupDatabase = "folio.templates.setup.database"
  static let setupUsual = "folio.templates.setup.usual"
  static let setupAddQuestion = "folio.templates.setup.add-question"
  static let questionEdit = "folio.templates.setup.question-edit"
  static let questionCopy = "folio.templates.setup.question-copy"
  static let questionUp = "folio.templates.setup.question-up"
  static let questionDown = "folio.templates.setup.question-down"
  static let questionDelete = "folio.templates.setup.question-delete"
  static let setupAddSection = "folio.templates.setup.add-section"
  static let repeatFrequency = "folio.templates.setup.repeat-frequency"
  static let repeatInterval = "folio.templates.setup.repeat-interval"
  static let repeatStart = "folio.templates.setup.repeat-start"
  static let repeatHasEnd = "folio.templates.setup.repeat-has-end"
  static let repeatEnd = "folio.templates.setup.repeat-end"
  static let repeatPaused = "folio.templates.setup.repeat-paused"
  static let repeatPlace = "folio.templates.setup.repeat-place"
  static let repeatProblem = "folio.templates.setup.repeat-problem"
  static let repeatNext = "folio.templates.setup.repeat-next"
  static let repeatLast = "folio.templates.setup.repeat-last"
  static let repeatMake = "folio.templates.setup.repeat-make"

  static let questionLabel = "folio.templates.question.label"
  static let questionType = "folio.templates.question.type"
  static let questionHelp = "folio.templates.question.help"
  static let questionRequired = "folio.templates.question.required"
  static let questionDefault = "folio.templates.question.default"
  static let defaultMenu = "folio.templates.question.default-menu"
  static let questionDefaultFlag = "folio.templates.question.default-flag"
  static let questionKey = "folio.templates.question.key"
  static let questionAddChoice = "folio.templates.question.add-choice"
  static let questionProblem = "folio.templates.question.problem"
  static let questionRemove = "folio.templates.question.remove"
  static let questionCancel = "folio.templates.question.cancel"
  static let questionSave = "folio.templates.question.save"
  static let questionDiscard = "folio.templates.question.discard"
  static let questionKeepEditing = "folio.templates.question.keep-editing"

  static let sectionCancel = "folio.templates.section.cancel"
  static let sectionSave = "folio.templates.section.save"
  static let sectionUnreadable = "folio.templates.section.unreadable"
  static let sectionShow = "folio.templates.section.show"
  static let sectionRemove = "folio.templates.section.remove"
  static let sectionRemoveConfirm = "folio.templates.section.remove-confirm"
  static let sectionRemoveCancel = "folio.templates.section.remove-cancel"

  static let conditionSubject = "folio.templates.condition.subject"
  static let conditionTest = "folio.templates.condition.test"
  static let conditionValue = "folio.templates.condition.value"

  static let saveName = "folio.templates.save.name"
  static let saveSubpages = "folio.templates.save.subpages"
  static let saveRows = "folio.templates.save.rows"
  static let saveCancel = "folio.templates.save.cancel"
  static let saveConfirm = "folio.templates.save.confirm"
  static let saveFailure = "folio.templates.save.failure"
  static let blocksIcon = "folio.templates.save-blocks.icon"
  static let blocksName = "folio.templates.save-blocks.name"
  static let blocksCancel = "folio.templates.save-blocks.cancel"
  static let blocksConfirm = "folio.templates.save-blocks.confirm"
  static let blocksFailure = "folio.templates.save-blocks.failure"

  static func answer(_ key: String) -> String { "folio.templates.answer.input.row.\(RowKey.make(key))" }
  static func answerProblem(_ key: String) -> String { "folio.templates.answer.problem.row.\(RowKey.make(key))" }
  static func question(_ key: String) -> String { "folio.templates.setup.question.row.\(RowKey.make(key))" }
  static func variable(_ text: String) -> String { "folio.templates.setup.variable.row.\(RowKey.make(text))" }
  static func addAnswering(_ key: String) -> String { "folio.templates.setup.add-answering.row.\(RowKey.make(key))" }
  static func weekday(_ day: Int) -> String { "folio.templates.setup.weekday.row.\(day)" }
  static func choice(_ index: Int) -> String { "folio.templates.question.choice.row.\(index)" }
  static func choiceRemove(_ index: Int) -> String { "folio.templates.question.choice-remove.row.\(index)" }
  static func defaultVariable(_ text: String) -> String { "folio.templates.question.variable.row.\(RowKey.make(text))" }
  static func subjectChoice(_ key: String) -> String { "folio.templates.condition.subject.row.\(RowKey.make(key))" }
  static func testChoice(_ key: String) -> String { "folio.templates.condition.test.row.\(RowKey.make(key))" }
  static func valueChoice(_ key: String) -> String { "folio.templates.condition.value.row.\(RowKey.make(key))" }

  static let fixed: [String] = [
    undo, toastOpen, preview, listNew, listNewPage, listNewDatabase, listNewBlock, listMore, listDeleted, listFailed, listTryAgain, listNoResults, listEmptyNew, cardUse, cardEdit,
    cardDuplicate, cardEarlier, cardLater, cardDelete, cardDeleteConfirm, cardDeleteCancel,
    galleryClose, galleryConfirm, galleryRepeats, repeatingAdd, repeatingCancel, deletedDone, deletedEmpty, deletedFailed,
    deletedFailure,
    deletedTryAgain, deletedConfirm, deletedCancel, pickerCancel, pickerCreate, pickerDiscard, pickerKeepEditing, pickerSearch, pickerBack, pickerNoResults,
    pickerNothingChosen, pickerFailed, pickerFailure, pickerTryAgain, pickerListTryAgain, pickerRepeats, pickerInsertAs, pickerCopy, pickerSynced, pickerTitle, pickerPlace,
    placeCancel, placeChoose,
    editorMode, editorContent, editorSetup, editorPreview, editorPanel, editorMore, editorUse, editorDuplicate, editorDelete, editorDeleteConfirm, editorDeleteCancel, editorFailed,
    editorTryAgain, editorWaiting, editorGone, editorRestore, editorAllTemplates, setupIcon, setupName, setupSummary, setupDatabase, setupUsual, setupAddQuestion, questionEdit,
    questionCopy, questionUp, questionDown, questionDelete, setupAddSection, repeatFrequency, repeatInterval, repeatStart, repeatHasEnd, repeatEnd, repeatPaused, repeatPlace,
    repeatProblem, repeatNext, repeatLast, repeatMake, questionLabel, questionType, questionHelp, questionRequired, questionDefault, defaultMenu, questionDefaultFlag, questionKey,
    questionAddChoice, questionProblem, questionRemove, questionCancel, questionSave, questionDiscard, questionKeepEditing, sectionCancel, sectionSave, sectionUnreadable,
    sectionShow,
    sectionRemove, sectionRemoveConfirm, sectionRemoveCancel, conditionSubject, conditionTest, conditionValue, saveName, saveSubpages, saveRows, saveCancel, saveConfirm,
    saveFailure, blocksIcon, blocksName, blocksCancel, blocksConfirm, blocksFailure,
  ]
}
