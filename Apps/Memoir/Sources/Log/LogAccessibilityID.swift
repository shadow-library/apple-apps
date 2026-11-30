import Foundation

nonisolated enum LogAccessibilityID {
  static let journalEditor = "memoir.log.journal.editor"
  static let journalSave = "memoir.log.journal.save"
  static let journalSearch = "memoir.log.journal.search"
  static let journalShowMore = "memoir.log.journal.show-more"
  static let journalEmpty = "memoir.log.journal.empty"
  static let journalNoMatches = "memoir.log.journal.no-matches"
  static let journalUnreadable = "memoir.log.journal.unreadable"
  static let journalLoadFailure = "memoir.log.journal.load-failure"
  static let journalSaveFailure = "memoir.log.journal.save-failure"
  static let journalSaveConfirmation = "memoir.log.journal.save-confirmation"
  static let journalCapNote = "memoir.log.journal.cap-note"
  static let journalCancel = "memoir.log.journal.cancel"
  static let journalDiscard = "memoir.log.journal.discard"
  static let journalKeepEditing = "memoir.log.journal.keep-editing"

  static let mealsAdd = "memoir.log.meals.add"
  static let mealsNewPreset = "memoir.log.meals.new-preset"
  static let mealsEmpty = "memoir.log.meals.empty"
  static let mealsPresetsEmpty = "memoir.log.meals.presets-empty"
  static let mealsPresetEdit = "memoir.log.meals.preset-edit"
  static let mealsPresetDelete = "memoir.log.meals.preset-delete"
  static let mealsLoadFailure = "memoir.log.meals.load-failure"
  static let mealsSaveFailure = "memoir.log.meals.save-failure"
  static let mealsSaveConfirmation = "memoir.log.meals.save-confirmation"
  static let mealsCapNote = "memoir.log.meals.cap-note"
  static let mealsRelogNote = "memoir.log.meals.relog-note"

  static let mealEntryName = "memoir.log.meal-entry.name"
  static let mealEntryCalories = "memoir.log.meal-entry.calories"
  static let mealEntryKind = "memoir.log.meal-entry.kind"
  static let mealEntryFailure = "memoir.log.meal-entry.failure"
  static let mealEntryCapNote = "memoir.log.meal-entry.cap-note"

  static let mealPresetName = "memoir.log.meal-preset.name"
  static let mealPresetCalories = "memoir.log.meal-preset.calories"
  static let mealPresetKind = "memoir.log.meal-preset.kind"
  static let mealPresetFailure = "memoir.log.meal-preset.failure"

  static let bodyNewMetric = "memoir.log.body.new-metric"
  static let bodyMetricEdit = "memoir.log.body.metric-edit"
  static let bodyMetricDelete = "memoir.log.body.metric-delete"
  static let bodyOfferFeedback = "memoir.log.body.offer-feedback"
  static let bodyLoadFailure = "memoir.log.body.load-failure"
  static let bodySaveFailure = "memoir.log.body.save-failure"
  static let bodySaveConfirmation = "memoir.log.body.save-confirmation"

  static let metricFormName = "memoir.log.metric-form.name"
  static let metricFormUnit = "memoir.log.metric-form.unit"
  static let metricFormValueType = "memoir.log.metric-form.value-type"
  static let metricFormDirection = "memoir.log.metric-form.direction"
  static let metricFormClass = "memoir.log.metric-form.class"
  static let metricFormFailure = "memoir.log.metric-form.failure"

  static let weightUnit = "memoir.log.weight.unit"
  static let weightToday = "memoir.log.weight.today"
  static let weightInput = "memoir.log.weight.input"
  static let weightSave = "memoir.log.weight.save"
  static let weightReplace = "memoir.log.weight.replace"
  static let weightReplaceCancel = "memoir.log.weight.replace-cancel"
  static let weightEmptyTrend = "memoir.log.weight.empty-trend"
  static let weightEmptyEntries = "memoir.log.weight.empty-entries"
  static let weightLoadFailure = "memoir.log.weight.load-failure"
  static let weightSaveFailure = "memoir.log.weight.save-failure"
  static let weightSaveConfirmation = "memoir.log.weight.save-confirmation"
  static let weightCapNote = "memoir.log.weight.cap-note"

  static let sideQuestsName = "memoir.log.side-quests.name"
  static let sideQuestsStat = "memoir.log.side-quests.stat"
  static let sideQuestsSave = "memoir.log.side-quests.save"
  static let sideQuestsSearch = "memoir.log.side-quests.search"
  static let sideQuestsShowMore = "memoir.log.side-quests.show-more"
  static let sideQuestsEmpty = "memoir.log.side-quests.empty"
  static let sideQuestsNoMatches = "memoir.log.side-quests.no-matches"
  static let sideQuestsLoadFailure = "memoir.log.side-quests.load-failure"
  static let sideQuestsSaveFailure = "memoir.log.side-quests.save-failure"
  static let sideQuestsSaveConfirmation = "memoir.log.side-quests.save-confirmation"
  static let sideQuestsCapNote = "memoir.log.side-quests.cap-note"
  static let metricFormCancel = "memoir.log.metric-form.cancel"
  static let metricFormSave = "memoir.log.metric-form.save"
  static let mealEntryCancel = "memoir.log.meal-entry.cancel"
  static let mealEntrySave = "memoir.log.meal-entry.save"
  static let mealPresetCancel = "memoir.log.meal-preset.cancel"
  static let mealPresetSave = "memoir.log.meal-preset.save"
  static let mealEntryCaloriesProblem = "memoir.log.meal-entry.calories-problem"
  static let mealPresetCaloriesProblem = "memoir.log.meal-preset.calories-problem"
  static let weightProblem = "memoir.log.weight.problem"

  static let fixed: [String] = [
    journalEditor, journalSave, journalSearch, journalShowMore, journalEmpty, journalNoMatches, journalUnreadable, journalLoadFailure, journalSaveFailure,
    journalSaveConfirmation, journalCapNote, journalCancel, journalDiscard, journalKeepEditing,
    mealsAdd, mealsNewPreset, mealsEmpty, mealsPresetsEmpty, mealsPresetEdit, mealsPresetDelete, mealsLoadFailure, mealsSaveFailure, mealsSaveConfirmation,
    mealsCapNote, mealsRelogNote,
    mealEntryName, mealEntryCalories, mealEntryKind, mealEntryFailure, mealEntryCapNote,
    mealPresetName, mealPresetCalories, mealPresetKind, mealPresetFailure,
    bodyNewMetric, bodyMetricEdit, bodyMetricDelete, bodyOfferFeedback, bodyLoadFailure, bodySaveFailure, bodySaveConfirmation,
    metricFormName, metricFormUnit, metricFormValueType, metricFormDirection, metricFormClass, metricFormFailure,
    weightUnit, weightToday, weightInput, weightSave, weightReplace, weightReplaceCancel, weightEmptyTrend, weightEmptyEntries, weightLoadFailure,
    weightSaveFailure, weightSaveConfirmation, weightCapNote,
    sideQuestsName, sideQuestsStat, sideQuestsSave, sideQuestsSearch, sideQuestsShowMore, sideQuestsEmpty, sideQuestsNoMatches, sideQuestsLoadFailure,
    sideQuestsSaveFailure, sideQuestsSaveConfirmation, sideQuestsCapNote,
    metricFormCancel, metricFormSave, mealEntryCancel, mealEntrySave, mealPresetCancel, mealPresetSave, mealEntryCaloriesProblem, mealPresetCaloriesProblem, weightProblem,
  ]

  static func journalMood(_ key: String) -> String { "memoir.log.journal.mood.\(slug(key))" }
  static func journalTool(_ key: String) -> String { "memoir.log.journal.tool.\(slug(key))" }
  static func journalEntry(_ key: String) -> String { "memoir.log.journal.row.\(slug(key))" }
  static func meal(_ key: String) -> String { "memoir.log.meals.row.\(slug(key))" }
  static func mealPreset(_ key: String) -> String { "memoir.log.meals.preset.row.\(slug(key))" }
  static func mealPresetMenu(_ key: String) -> String { "memoir.log.meals.preset-menu.row.\(slug(key))" }
  static func mealPresetChip(_ key: String) -> String { "memoir.log.meals.preset-chip.row.\(slug(key))" }
  static func mealEntryPresetChip(_ key: String) -> String { "memoir.log.meal-entry.preset-chip.row.\(slug(key))" }
  static func bodyOffer(_ key: String) -> String { "memoir.log.body.offer.row.\(slug(key))" }
  static func bodyOfferComplete(_ key: String) -> String { "memoir.log.body.offer-complete.row.\(slug(key))" }
  static func bodyValue(_ key: String) -> String { "memoir.log.body.value.row.\(slug(key))" }
  static func bodyThresholdBadge(_ key: String) -> String { "memoir.log.body.threshold.row.\(slug(key))" }
  static func bodyEntry(_ key: String) -> String { "memoir.log.body.entry.row.\(slug(key))" }
  static func bodySave(_ key: String) -> String { "memoir.log.body.save.row.\(slug(key))" }
  static func bodyClear(_ key: String) -> String { "memoir.log.body.clear.row.\(slug(key))" }
  static func bodyMenu(_ key: String) -> String { "memoir.log.body.menu.row.\(slug(key))" }
  static func weightEntry(_ key: String) -> String { "memoir.log.weight.row.\(slug(key))" }
  static func sideQuest(_ key: String) -> String { "memoir.log.side-quests.row.\(slug(key))" }
  static func bodyEntryProblem(_ key: String) -> String { "memoir.log.body.entry-problem.row.\(slug(key))" }

  private static func slug(_ key: String) -> String {
    String(String.UnicodeScalarView(key.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? $0 : "-" }))
  }
}
