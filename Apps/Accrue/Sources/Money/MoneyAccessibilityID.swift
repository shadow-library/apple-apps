import Foundation

nonisolated enum MoneyAccessibilityID {
  static let overviewSubscriptionsMonthly = "accrue.money.overview.subscriptions-monthly"
  static let overviewDueHeading = "accrue.money.overview.due-heading"
  static let overviewDueFailure = "accrue.money.overview.due-failure"
  static let overviewDueNotice = "accrue.money.overview.due-notice"
  static let overviewSavingsOpen = "accrue.money.overview.savings-open"
  static let budgetsPlanTrip = "accrue.money.budgets.plan-trip"
  static let expensesAdd = "accrue.money.expenses.add"
  static let expensesMenu = "accrue.money.expenses.menu"
  static let stateFailed = "accrue.money.state.failed"
  static let overviewAddExpense = "accrue.money.overview.add-expense"
  static let bankMessageOpen = "accrue.money.bank-message.open"
  static let bankMessagePaste = "accrue.money.bank-message.paste"
  static let bankMessageCancel = "accrue.money.bank-message.cancel"
  static let bankMessageFeedback = "accrue.money.bank-message.feedback"
  static let bankMessagePossibleDuplicate = "accrue.money.bank-message.possible-duplicate"
  static let stateLoading = "accrue.money.state.loading"
  static let overviewUnreadableNote = "accrue.money.overview.unreadable-note"
  static let overviewBudgetsManage = "accrue.money.overview.budgets-manage"
  static let overviewBudgetsUnreadable = "accrue.money.overview.budgets-unreadable"
  static let overviewRange = "accrue.money.overview.range"
  static let overviewSubscriptionsAll = "accrue.money.overview.subscriptions-all"
  static let overviewPeriodPrevious = "accrue.money.overview.period-previous"
  static let overviewPeriodNext = "accrue.money.overview.period-next"
  static let overviewPeriodTitle = "accrue.money.overview.period-title"
  static let overviewBudgetsByMonth = "accrue.money.overview.budgets-by-month"
  static let overviewExpensesHeading = "accrue.money.overview.expenses-heading"
  static let overviewExpensesSeeAll = "accrue.money.overview.expenses-see-all"
  static let budgetsTrendHeading = "accrue.money.budgets.trend-heading"
  static let budgetsTrendBudget = "accrue.money.budgets.trend-budget"
  static let budgetsTrendChart = "accrue.money.budgets.trend-chart"

  static let budgetsAdd = "accrue.money.budgets.add"
  static let budgetsFailure = "accrue.money.budgets.failure"
  static let budgetsEndedShowAll = "accrue.money.budgets.ended-show-all"
  static let budgetsUnreadable = "accrue.money.budgets.unreadable"
  static let budgetsDeleteConfirm = "accrue.money.budgets.delete-confirm"
  static let budgetsDeleteCancel = "accrue.money.budgets.delete-cancel"

  static let budgetFormFailure = "accrue.money.budget-form.failure"
  static let budgetFormKind = "accrue.money.budget-form.kind"
  static let budgetFormName = "accrue.money.budget-form.name"
  static let budgetFormNameIssue = "accrue.money.budget-form.name-issue"
  static let budgetFormCurrency = "accrue.money.budget-form.currency"
  static let budgetFormFrom = "accrue.money.budget-form.from"
  static let budgetFormThrough = "accrue.money.budget-form.through"
  static let budgetFormDatesIssue = "accrue.money.budget-form.dates-issue"
  static let budgetFormLimit = "accrue.money.budget-form.limit"
  static let budgetFormLimitIssue = "accrue.money.budget-form.limit-issue"
  static let budgetFormLimitNoteStaged = "accrue.money.budget-form.limit-note-staged"
  static let budgetFormLimitNoteApplied = "accrue.money.budget-form.limit-note-applied"
  static let budgetFormLimitNoteAppliedDropping = "accrue.money.budget-form.limit-note-applied-dropping"
  static let budgetFormLimitNoteRefused = "accrue.money.budget-form.limit-note-refused"
  static let budgetFormReducesForTrips = "accrue.money.budget-form.reduces-for-trips"
  static let budgetFormReductionRefused = "accrue.money.budget-form.reduction-refused"
  static let budgetFormReduction = "accrue.money.budget-form.reduction"
  static let budgetFormDelete = "accrue.money.budget-form.delete"
  static let budgetFormDeleteRefused = "accrue.money.budget-form.delete-refused"
  static let budgetFormDeleteConfirm = "accrue.money.budget-form.delete-confirm"
  static let budgetFormDeleteCancel = "accrue.money.budget-form.delete-cancel"
  static let budgetFormCancel = "accrue.money.budget-form.cancel"
  static let budgetFormSave = "accrue.money.budget-form.save"
  static let budgetFormSuggestion = "accrue.money.budget-form.suggestion"
  static let budgetFormUseSuggestion = "accrue.money.budget-form.use-suggestion"

  static let budgetChipPicker = "accrue.money.budget-chip.picker"
  static let budgetChipReasonTrip = "accrue.money.budget-chip.reason-trip"
  static let budgetChipReasonChosen = "accrue.money.budget-chip.reason-chosen"
  static let budgetChipReasonSubscription = "accrue.money.budget-chip.reason-subscription"
  static let budgetChipReasonNotCovering = "accrue.money.budget-chip.reason-not-covering"

  static let expensesAddEmpty = "accrue.money.expenses.add-empty"
  static let expensesShowMore = "accrue.money.expenses.show-more"
  static let expensesCount = "accrue.money.expenses.count"
  static let expensesFilters = "accrue.money.expenses.filters"
  static let expensesSummary = "accrue.money.expenses.summary"
  static let expensesClearFilters = "accrue.money.expenses.clear-filters"
  static let expensesClearEmpty = "accrue.money.expenses.clear-empty"

  static let expenseFiltersDates = "accrue.money.expense-filters.dates"
  static let expenseFiltersMonth = "accrue.money.expense-filters.month"
  static let expenseFiltersTrip = "accrue.money.expense-filters.trip"
  static let expenseFiltersFrom = "accrue.money.expense-filters.from"
  static let expenseFiltersThrough = "accrue.money.expense-filters.through"
  static let expenseFiltersDatesIssue = "accrue.money.expense-filters.dates-issue"
  static let expenseFiltersAmountComparison = "accrue.money.expense-filters.amount-comparison"
  static let expenseFiltersAmountCurrency = "accrue.money.expense-filters.amount-currency"
  static let expenseFiltersAmount = "accrue.money.expense-filters.amount"
  static let expenseFiltersAmountIssue = "accrue.money.expense-filters.amount-issue"
  static let expenseFiltersReset = "accrue.money.expense-filters.reset"
  static let expenseFiltersApply = "accrue.money.expense-filters.apply"
  static let expenseFiltersCancel = "accrue.money.expense-filters.cancel"

  static let expenseFormFailure = "accrue.money.expense-form.failure"
  static let expenseFormAmount = "accrue.money.expense-form.amount"
  static let expenseFormAmountIssue = "accrue.money.expense-form.amount-issue"
  static let expenseFormCurrency = "accrue.money.expense-form.currency"
  static let expenseFormCurrencyLocked = "accrue.money.expense-form.currency-locked"
  static let expenseFormRefundNote = "accrue.money.expense-form.refund-note"
  static let expenseFormCategory = "accrue.money.expense-form.category"
  static let expenseFormDate = "accrue.money.expense-form.date"
  static let expenseFormPeriodIssue = "accrue.money.expense-form.period-issue"
  static let expenseFormNote = "accrue.money.expense-form.note"
  static let expenseFormMerchant = "accrue.money.expense-form.merchant"
  static let expenseFormFromSavings = "accrue.money.expense-form.from-savings"
  static let expenseFormFromSavingsIssue = "accrue.money.expense-form.from-savings-issue"
  static let expenseFormSavingsNoteGoal = "accrue.money.expense-form.savings-note-goal"
  static let expenseFormSavingsNoteAvailable = "accrue.money.expense-form.savings-note-available"
  static let expenseFormGoal = "accrue.money.expense-form.goal"
  static let expenseFormCancel = "accrue.money.expense-form.cancel"
  static let expenseFormSave = "accrue.money.expense-form.save"

  static let expenseEdit = "accrue.money.expense.edit"
  static let expenseRefund = "accrue.money.expense.refund"
  static let expenseDelete = "accrue.money.expense.delete"
  static let expenseDeleteConfirm = "accrue.money.expense.delete-confirm"
  static let expenseDeleteCancel = "accrue.money.expense.delete-cancel"
  static let expenseFailure = "accrue.money.expense.failure"
  static let expenseSummary = "accrue.money.expense.summary"
  static let expenseRefundedBadgeFull = "accrue.money.expense.refunded-badge-full"
  static let expenseRefundedBadgePartial = "accrue.money.expense.refunded-badge-partial"
  static let expenseRefundNote = "accrue.money.expense.refund-note"
  static let expenseCategory = "accrue.money.expense.category"
  static let expenseReceiptBadge = "accrue.money.expense.receipt-badge"
  static let expenseNote = "accrue.money.expense.note"
  static let expenseMerchant = "accrue.money.expense.merchant"
  static let expenseDate = "accrue.money.expense.date"
  static let expenseLogged = "accrue.money.expense.logged"
  static let expenseHistoryEmpty = "accrue.money.expense.history-empty"
  static let expenseUndo = "accrue.money.expense.undo"
  static let expenseBack = "accrue.money.expense.back"

  static let refundFailure = "accrue.money.refund.failure"
  static let refundMode = "accrue.money.refund.mode"
  static let refundAmount = "accrue.money.refund.amount"
  static let refundAmountIssue = "accrue.money.refund.amount-issue"
  static let refundReturnedNote = "accrue.money.refund.returned-note"
  static let refundCancel = "accrue.money.refund.cancel"
  static let refundSave = "accrue.money.refund.save"

  static let categoriesFailure = "accrue.money.categories.failure"
  static let categoriesNotice = "accrue.money.categories.notice"
  static let categoriesCategoriseNow = "accrue.money.categories.categorise-now"

  static let subscriptionsAdd = "accrue.money.subscriptions.add"
  static let subscriptionsAddEmpty = "accrue.money.subscriptions.add-empty"
  static let subscriptionsFailure = "accrue.money.subscriptions.failure"
  static let subscriptionsNotice = "accrue.money.subscriptions.notice"

  static let subscriptionFormFailure = "accrue.money.subscription-form.failure"
  static let subscriptionFormReadOnly = "accrue.money.subscription-form.read-only"
  static let subscriptionFormName = "accrue.money.subscription-form.name"
  static let subscriptionFormNameIssue = "accrue.money.subscription-form.name-issue"
  static let subscriptionFormAmount = "accrue.money.subscription-form.amount"
  static let subscriptionFormAmountIssue = "accrue.money.subscription-form.amount-issue"
  static let subscriptionFormCurrency = "accrue.money.subscription-form.currency"
  static let subscriptionFormFrequency = "accrue.money.subscription-form.frequency"
  static let subscriptionFormCustomInterval = "accrue.money.subscription-form.custom-interval"
  static let subscriptionFormNextDue = "accrue.money.subscription-form.next-due"
  static let subscriptionFormDueIssue = "accrue.money.subscription-form.due-issue"
  static let subscriptionFormCategory = "accrue.money.subscription-form.category"
  static let subscriptionFormReminder = "accrue.money.subscription-form.reminder"
  static let subscriptionFormReminderLead = "accrue.money.subscription-form.reminder-lead"
  static let subscriptionFormPause = "accrue.money.subscription-form.pause"
  static let subscriptionFormDelete = "accrue.money.subscription-form.delete"
  static let subscriptionFormDeleteConfirm = "accrue.money.subscription-form.delete-confirm"
  static let subscriptionFormDeleteCancel = "accrue.money.subscription-form.delete-cancel"
  static let subscriptionFormCancel = "accrue.money.subscription-form.cancel"
  static let subscriptionFormSave = "accrue.money.subscription-form.save"

  static let goalsAdd = "accrue.money.goals.add"
  static let goalsFailure = "accrue.money.goals.failure"
  static let goalsNotice = "accrue.money.goals.notice"

  static let goalEdit = "accrue.money.goal.edit"
  static let goalFailure = "accrue.money.goal.failure"
  static let goalNoticeBought = "accrue.money.goal.notice-bought"
  static let goalNoticeSetAside = "accrue.money.goal.notice-set-aside"
  static let goalNoticeDeleted = "accrue.money.goal.notice-deleted"
  static let goalProgress = "accrue.money.goal.progress"
  static let goalHeld = "accrue.money.goal.held"
  static let goalTargetDate = "accrue.money.goal.target-date"
  static let goalForecast = "accrue.money.goal.forecast"
  static let goalNeed = "accrue.money.goal.need"
  static let goalLogPurchase = "accrue.money.goal.log-purchase"
  static let goalMarkBought = "accrue.money.goal.mark-bought"
  static let goalSetAside = "accrue.money.goal.set-aside"
  static let goalDelete = "accrue.money.goal.delete"
  static let goalConfirm = "accrue.money.goal.confirm"
  static let goalConfirmCancel = "accrue.money.goal.confirm-cancel"

  static let goalFormFailure = "accrue.money.goal-form.failure"
  static let goalFormName = "accrue.money.goal-form.name"
  static let goalFormTarget = "accrue.money.goal-form.target"
  static let goalFormTargetIssue = "accrue.money.goal-form.target-issue"
  static let goalFormHasDate = "accrue.money.goal-form.has-date"
  static let goalFormDate = "accrue.money.goal-form.date"
  static let goalFormCancel = "accrue.money.goal-form.cancel"
  static let goalFormSave = "accrue.money.goal-form.save"

  static let budgetFormGone = "accrue.money.budget-form.gone"
  static let budgetFormLoadFailure = "accrue.money.budget-form.load-failure"
  static let expenseGone = "accrue.money.expense.gone"
  static let expenseUnreadable = "accrue.money.expense.unreadable"
  static let expenseDeleted = "accrue.money.expense.deleted"
  static let expenseFormLoadFailure = "accrue.money.expense-form.load-failure"
  static let goalFormGone = "accrue.money.goal-form.gone"
  static let goalFormFull = "accrue.money.goal-form.full"
  static let goalFormLoadFailure = "accrue.money.goal-form.load-failure"
  static let goalGone = "accrue.money.goal.gone"
  static let goalDeletedBack = "accrue.money.goal.deleted-back"
  static let subscriptionFormGone = "accrue.money.subscription-form.gone"
  static let subscriptionFormLoadFailure = "accrue.money.subscription-form.load-failure"

  static let overviewPresetsHeading = "accrue.money.overview.presets-heading"
  static let overviewPresetsEdit = "accrue.money.overview.presets-edit"
  static let overviewPresetsEmpty = "accrue.money.overview.presets-empty"
  static let expenseMore = "accrue.money.expense.more"
  static let expenseSaveAsPreset = "accrue.money.expense.save-as-preset"
  static let expenseFormPresetsHeading = "accrue.money.expense-form.presets-heading"
  static let presetsAdd = "accrue.money.presets.add"
  static let presetsAddEmpty = "accrue.money.presets.add-empty"
  static let presetsEmpty = "accrue.money.presets.empty"
  static let presetsEditMode = "accrue.money.presets.edit-mode"
  static let presetsFailure = "accrue.money.presets.failure"
  static let presetsLimit = "accrue.money.presets.limit"
  static let presetsDeleteConfirm = "accrue.money.presets.delete-confirm"
  static let presetsDeleteCancel = "accrue.money.presets.delete-cancel"
  static let presetFormFailure = "accrue.money.preset-form.failure"
  static let presetFormReadOnly = "accrue.money.preset-form.read-only"
  static let presetFormName = "accrue.money.preset-form.name"
  static let presetFormNameIssue = "accrue.money.preset-form.name-issue"
  static let presetFormPrice = "accrue.money.preset-form.price"
  static let presetFormPriceIssue = "accrue.money.preset-form.price-issue"
  static let presetFormCurrency = "accrue.money.preset-form.currency"
  static let presetFormCategory = "accrue.money.preset-form.category"
  static let presetFormMerchant = "accrue.money.preset-form.merchant"
  static let presetFormAsksQuantity = "accrue.money.preset-form.asks-quantity"
  static let presetFormCancel = "accrue.money.preset-form.cancel"
  static let presetFormSave = "accrue.money.preset-form.save"
  static let presetFormGone = "accrue.money.preset-form.gone"
  static let presetFormLoadFailure = "accrue.money.preset-form.load-failure"
  static let presetsRelogNote = "accrue.money.presets.relog-note"
  static let presetsLogFailure = "accrue.money.presets.log-failure"
  static let presetToastUndo = "accrue.money.presets.toast-undo"
  static let presetQuantityField = "accrue.money.preset-quantity.field"
  static let presetQuantityStepper = "accrue.money.preset-quantity.stepper"
  static let presetQuantityIssue = "accrue.money.preset-quantity.issue"
  static let presetQuantityTotal = "accrue.money.preset-quantity.total"
  static let presetQuantityFailure = "accrue.money.preset-quantity.failure"
  static let presetQuantityEditDetails = "accrue.money.preset-quantity.edit-details"
  static let presetQuantityCancel = "accrue.money.preset-quantity.cancel"
  static let presetQuantityLog = "accrue.money.preset-quantity.log"

  static let budgetChipOnly = "accrue.money.budget-chip.only"
  static let budgetChipReasonMonthly = "accrue.money.budget-chip.reason-monthly"
  static let budgetChipReasonMissing = "accrue.money.budget-chip.reason-missing"
  static let budgetsEmpty = "accrue.money.budgets.empty"
  static let budgetsEmptyAdd = "accrue.money.budgets.empty-add"
  static let expenseFormNoBudget = "accrue.money.expense-form.no-budget"
  static let expenseFormAddBudget = "accrue.money.expense-form.add-budget"
  static let expenseUnbudgeted = "accrue.money.expense.unbudgeted"
  static let expenseBudget = "accrue.money.expense.budget"
  static let overviewNoBudget = "accrue.money.overview.no-budget"
  static let overviewAddBudget = "accrue.money.overview.add-budget"
  static let goalsNoBudget = "accrue.money.goals.no-budget"
  static let goalsAddBudget = "accrue.money.goals.add-budget"
  static let goalFormNoBudget = "accrue.money.goal-form.no-budget"
  static let goalFormAddBudget = "accrue.money.goal-form.add-budget"
  static let goalFormCurrency = "accrue.money.goal-form.currency"
  static let subscriptionFormNoBudget = "accrue.money.subscription-form.no-budget"
  static let subscriptionFormAddBudget = "accrue.money.subscription-form.add-budget"
  static let presetFormNoBudget = "accrue.money.preset-form.no-budget"
  static let presetFormAddBudget = "accrue.money.preset-form.add-budget"
  static let expensesMenuImport = "accrue.money.expenses.menu-import"

  static let formDiscard = "accrue.money.form.discard"
  static let formKeepEditing = "accrue.money.form.keep-editing"
  static let expenseFormClosedNote = "accrue.money.expense-form.closed-note"
  static let expenseFormGoalIssue = "accrue.money.expense-form.goal-issue"
  static let goalBuyFrom = "accrue.money.goal.buy-from"
  static let savingsOrderNote = "accrue.money.goals.order-note"
  static let expenseSubscription = "accrue.money.expense.subscription"
  static let expenseFromSavings = "accrue.money.expense.from-savings"
  static let expenseGoal = "accrue.money.expense.goal"

  static let categoriesAdd = "accrue.money.categories.add"
  static let categoryNameField = "accrue.money.categories.name-field"
  static let categoryNameSave = "accrue.money.categories.name-save"
  static let categoryNameCancel = "accrue.money.categories.name-cancel"

  static let overviewDueUndo = "accrue.money.overview.due-undo"
  static let subscriptionsUndo = "accrue.money.subscriptions.undo"
  static let expensesEmpty = "accrue.money.expenses.empty"

  static let presetFormDelete = "accrue.money.preset-form.delete"
  static let refundFullAmount = "accrue.money.refund.full-amount"

  static let fixed: [String] = [
    presetFormDelete,
    refundFullAmount,
    overviewDueUndo,
    subscriptionsUndo,
    expensesEmpty,
    categoriesAdd,
    categoryNameField,
    categoryNameSave,
    categoryNameCancel,
    formDiscard,
    formKeepEditing,
    expenseFormClosedNote,
    expenseFormGoalIssue,
    goalBuyFrom,
    savingsOrderNote,
    expenseSubscription,
    expenseFromSavings,
    expenseGoal,
    budgetChipOnly,
    budgetChipReasonMonthly,
    budgetChipReasonMissing,
    budgetsEmpty,
    budgetsEmptyAdd,
    expenseFormNoBudget,
    expenseFormAddBudget,
    expenseUnbudgeted,
    expenseBudget,
    overviewNoBudget,
    overviewAddBudget,
    goalsNoBudget,
    goalsAddBudget,
    goalFormNoBudget,
    goalFormAddBudget,
    goalFormCurrency,
    subscriptionFormNoBudget,
    subscriptionFormAddBudget,
    presetFormNoBudget,
    presetFormAddBudget,
    expensesMenuImport,
    overviewDueHeading, overviewDueFailure, overviewDueNotice, overviewSavingsOpen, budgetsPlanTrip, expensesAdd, expensesMenu, bankMessageOpen, bankMessagePaste,
    bankMessageCancel, bankMessageFeedback, bankMessagePossibleDuplicate,
    overviewSubscriptionsMonthly,
    stateFailed,
    overviewAddExpense,
    stateLoading,
    overviewUnreadableNote,
    overviewBudgetsManage,
    overviewBudgetsUnreadable,
    overviewRange,
    overviewSubscriptionsAll,
    overviewPeriodPrevious,
    overviewPeriodNext,
    overviewPeriodTitle,
    overviewBudgetsByMonth,
    overviewExpensesHeading,
    overviewExpensesSeeAll,
    budgetsTrendHeading,
    budgetsTrendBudget,
    budgetsTrendChart,
    budgetsAdd,
    budgetsFailure,
    budgetsEndedShowAll,
    budgetsUnreadable,
    budgetsDeleteConfirm,
    budgetsDeleteCancel,
    budgetFormFailure,
    budgetFormKind,
    budgetFormName,
    budgetFormNameIssue,
    budgetFormCurrency,
    budgetFormFrom,
    budgetFormThrough,
    budgetFormDatesIssue,
    budgetFormLimit,
    budgetFormLimitIssue,
    budgetFormLimitNoteStaged,
    budgetFormLimitNoteApplied,
    budgetFormLimitNoteAppliedDropping,
    budgetFormLimitNoteRefused,
    budgetFormReducesForTrips,
    budgetFormReductionRefused,
    budgetFormReduction,
    budgetFormDelete,
    budgetFormDeleteRefused,
    budgetFormDeleteConfirm,
    budgetFormDeleteCancel,
    budgetFormCancel,
    budgetFormSave,
    budgetFormSuggestion,
    budgetFormUseSuggestion,
    budgetChipPicker,
    budgetChipReasonTrip,
    budgetChipReasonChosen,
    budgetChipReasonSubscription,
    budgetChipReasonNotCovering,
    expensesAddEmpty,
    expensesShowMore,
    expensesCount,
    expensesFilters,

    expensesSummary,
    expensesClearFilters,
    expensesClearEmpty,
    expenseFiltersDates,
    expenseFiltersMonth,
    expenseFiltersTrip,
    expenseFiltersFrom,
    expenseFiltersThrough,
    expenseFiltersDatesIssue,
    expenseFiltersAmountComparison,
    expenseFiltersAmountCurrency,
    expenseFiltersAmount,
    expenseFiltersAmountIssue,
    expenseFiltersReset,
    expenseFiltersApply,
    expenseFiltersCancel,
    expenseFormFailure,
    expenseFormAmount,
    expenseFormAmountIssue,
    expenseFormCurrency,
    expenseFormCurrencyLocked,
    expenseFormRefundNote,
    expenseFormCategory,
    expenseFormDate,
    expenseFormPeriodIssue,
    expenseFormNote,
    expenseFormMerchant,
    expenseFormFromSavings,
    expenseFormFromSavingsIssue,
    expenseFormSavingsNoteGoal,
    expenseFormSavingsNoteAvailable,
    expenseFormGoal,
    expenseFormCancel,
    expenseFormSave,
    expenseEdit,
    expenseRefund,
    expenseDelete,
    expenseDeleteConfirm,
    expenseDeleteCancel,
    expenseFailure,
    expenseSummary,
    expenseRefundedBadgeFull,
    expenseRefundedBadgePartial,
    expenseRefundNote,
    expenseCategory,
    expenseReceiptBadge,
    expenseNote,
    expenseMerchant,
    expenseDate,
    expenseLogged,
    expenseHistoryEmpty,
    expenseUndo,
    expenseBack,
    refundFailure,
    refundMode,
    refundAmount,
    refundAmountIssue,
    refundReturnedNote,
    refundCancel,
    refundSave,
    categoriesFailure,
    categoriesNotice,
    categoriesCategoriseNow,
    subscriptionsAdd,
    subscriptionsAddEmpty,
    subscriptionsFailure,
    subscriptionsNotice,
    subscriptionFormFailure,
    subscriptionFormReadOnly,
    subscriptionFormName,
    subscriptionFormNameIssue,
    subscriptionFormAmount,
    subscriptionFormAmountIssue,
    subscriptionFormCurrency,
    subscriptionFormFrequency,
    subscriptionFormCustomInterval,
    subscriptionFormNextDue,
    subscriptionFormDueIssue,
    subscriptionFormCategory,
    subscriptionFormReminder,
    subscriptionFormReminderLead,
    subscriptionFormPause,
    subscriptionFormDelete,
    subscriptionFormDeleteConfirm,
    subscriptionFormDeleteCancel,
    subscriptionFormCancel,
    subscriptionFormSave,
    goalsAdd,
    goalsFailure,
    goalsNotice,
    goalEdit,
    goalFailure,
    goalNoticeBought,
    goalNoticeSetAside,
    goalNoticeDeleted,
    goalProgress,
    goalHeld,
    goalTargetDate,
    goalForecast,
    goalNeed,
    goalLogPurchase,
    goalMarkBought,
    goalSetAside,
    goalDelete,
    goalConfirm,
    goalConfirmCancel,
    goalFormFailure,
    goalFormName,
    goalFormTarget,
    goalFormTargetIssue,
    goalFormHasDate,
    goalFormDate,
    goalFormCancel,
    goalFormSave,
    budgetFormGone,
    budgetFormLoadFailure,
    expenseGone,
    expenseUnreadable,
    expenseDeleted,
    expenseFormLoadFailure,
    goalFormGone,
    goalFormFull,
    goalFormLoadFailure,
    goalGone,
    goalDeletedBack,
    subscriptionFormGone,
    subscriptionFormLoadFailure,
    overviewPresetsHeading,
    overviewPresetsEdit,
    overviewPresetsEmpty,
    expenseMore,
    expenseSaveAsPreset,
    expenseFormPresetsHeading,
    presetsAdd,
    presetsAddEmpty,
    presetsEmpty,
    presetsEditMode,
    presetsFailure,
    presetsLimit,
    presetsDeleteConfirm,
    presetsDeleteCancel,
    presetFormFailure,
    presetFormReadOnly,
    presetFormName,
    presetFormNameIssue,
    presetFormPrice,
    presetFormPriceIssue,
    presetFormCurrency,
    presetFormCategory,
    presetFormMerchant,
    presetFormAsksQuantity,
    presetFormCancel,
    presetFormSave,
    presetFormGone,
    presetFormLoadFailure,
    presetsRelogNote,
    presetsLogFailure,
    presetToastUndo,
    presetQuantityField,
    presetQuantityStepper,
    presetQuantityIssue,
    presetQuantityTotal,
    presetQuantityFailure,
    presetQuantityEditDetails,
    presetQuantityCancel,
    presetQuantityLog,
  ]

  static func overviewBudget(_ id: UUID) -> String { "accrue.money.overview.budget.row.\(key(id))" }
  static func overviewCategory(_ category: String) -> String { "accrue.money.overview.category.row.\(key(category))" }
  static func overviewSpentComparison(_ code: String) -> String { "accrue.money.overview.spent.row.\(key(code)).comparison" }
  static func overviewSpentShowAll(_ code: String) -> String { "accrue.money.overview.spent.row.\(key(code)).show-all" }
  static func overviewSavingsBalance(_ code: String) -> String { "accrue.money.overview.savings.row.\(key(code))" }
  static func savingsStanding(_ code: String) -> String { "accrue.money.savings.balance.row.\(key(code))" }
  static func savingsPace(_ code: String) -> String { "accrue.money.savings.pace.row.\(key(code))" }
  static func savingsLiveMonth(_ code: String) -> String { "accrue.money.savings.live-month.row.\(key(code))" }
  static func savingsBorrowing(_ code: String) -> String { "accrue.money.savings.borrowing.row.\(key(code))" }
  static func savingsShowEarlier(_ code: String) -> String { "accrue.money.savings.show-earlier.row.\(key(code))" }
  static func goalsAddEmpty(_ code: String) -> String { "accrue.money.goals.add-empty.row.\(key(code))" }
  static func overviewSpentTotal(_ code: String) -> String { "accrue.money.overview.spent.row.\(key(code))" }
  static func budgetsTrendTrip(_ id: UUID) -> String { "accrue.money.budgets.trend-trip.row.\(key(id))" }
  static func budgetRow(_ id: UUID) -> String { "accrue.money.budgets.row.\(key(id))" }
  static func expensesChip(_ chip: String) -> String { "accrue.money.expenses.chip.row.\(key(chip))" }
  static func expensesSection(_ section: String) -> String { "accrue.money.expenses.section.row.\(key(section))" }
  static func expenseFiltersCurrency(_ code: String) -> String { "accrue.money.expense-filters.currency.row.\(key(code))" }
  static func expenseFiltersBudget(_ id: UUID) -> String { "accrue.money.expense-filters.budget.row.\(key(id))" }
  static func expenseFiltersCategory(_ category: String) -> String { "accrue.money.expense-filters.category.row.\(key(category))" }
  static func expenseFiltersKind(_ kind: String) -> String { "accrue.money.expense-filters.kind.row.\(key(kind))" }
  static func budgetRowDelete(_ id: UUID) -> String { "accrue.money.budgets.row.\(key(id)).delete" }
  static func expenseRow(_ id: UUID) -> String { "accrue.money.expenses.row.\(key(id))" }
  static func expenseRowRefund(_ id: UUID) -> String { "accrue.money.expenses.row.\(key(id)).refund" }
  static func expenseHistoryLine(_ id: String) -> String { "accrue.money.expense.history-line.row.\(key(id))" }
  static func expenseRefundLine(_ id: String) -> String { "accrue.money.expense.refund-line.row.\(key(id))" }
  static func categoryRowMenu(_ category: String) -> String { "accrue.money.categories.row.\(key(category)).menu" }
  static func categoryRowEssential(_ category: String) -> String { "accrue.money.categories.row.\(key(category)).essential" }
  static func categoryRowEssentialState(_ category: String, _ state: String) -> String {
    "accrue.money.categories.row.\(key(category)).essential-state.\(key(state))"
  }
  static func categoryRowRename(_ category: String) -> String { "accrue.money.categories.row.\(key(category)).rename" }
  static func categoryRowDefault(_ category: String) -> String { "accrue.money.categories.row.\(key(category)).default" }
  static func categoryRowArchive(_ category: String) -> String { "accrue.money.categories.row.\(key(category)).archive" }
  static func subscriptionCollision(_ date: String) -> String { "accrue.money.subscriptions.collision.row.\(key(date))" }
  static func subscriptionsTotal(_ code: String) -> String { "accrue.money.subscriptions.total.row.\(key(code))" }
  static func subscriptionRow(_ id: UUID) -> String { "accrue.money.subscriptions.row.\(key(id))" }
  static func subscriptionRowConfirm(_ id: UUID) -> String { "accrue.money.subscriptions.row.\(key(id)).confirm" }
  static func subscriptionRowResume(_ id: UUID) -> String { "accrue.money.subscriptions.row.\(key(id)).resume" }
  static func goalRow(_ id: UUID) -> String { "accrue.money.goals.row.\(key(id))" }
  static func goalRowFillSooner(_ id: UUID) -> String { "accrue.money.goals.row.\(key(id)).fill-sooner" }
  static func goalRowFillLater(_ id: UUID) -> String { "accrue.money.goals.row.\(key(id)).fill-later" }
  static func goalSettledRow(_ id: UUID) -> String { "accrue.money.goals.settled.row.\(key(id))" }
  static func goalChip(_ id: UUID) -> String { "accrue.money.goals.chip.row.\(key(id))" }
  static func goalFormSymbol(_ symbol: String) -> String { "accrue.money.goal-form.symbol.row.\(key(symbol))" }
  static func presetRow(_ id: UUID) -> String { "accrue.money.presets.row.\(key(id))" }
  static func presetRowMoveUp(_ id: UUID) -> String { "accrue.money.presets.row.\(key(id)).move-up" }
  static func presetRowMoveDown(_ id: UUID) -> String { "accrue.money.presets.row.\(key(id)).move-down" }
  static func presetRowDelete(_ id: UUID) -> String { "accrue.money.presets.row.\(key(id)).delete" }
  static func presetRowSwipeDelete(_ id: UUID) -> String { "accrue.money.presets.row.\(key(id)).swipe-delete" }
  static func presetChip(_ id: UUID) -> String { "accrue.money.presets.chip.row.\(key(id))" }
  static func expenseFormPresetChip(_ id: UUID) -> String { "accrue.money.expense-form.preset.row.\(key(id))" }
  static func savingsMonth(_ code: String, _ month: String) -> String { "accrue.money.savings.month.row.\(key(code)).\(key(month))" }

  static func overviewDueConfirm(_ id: UUID) -> String { "accrue.money.overview.due.row.\(key(id)).confirm" }
  static func expensesSort(_ sort: String) -> String { "accrue.money.expenses.sort.row.\(key(sort))" }
  static func expensesMenuLink(_ destination: String) -> String { "accrue.money.expenses.menu.row.\(key(destination))" }

  static func rows(id: UUID) -> [String] {
    [
      overviewBudget(id), budgetRow(id), budgetRowDelete(id), expenseRow(id), expenseRowRefund(id), subscriptionRow(id),
      subscriptionRowConfirm(id), subscriptionRowResume(id), goalRow(id), goalRowFillSooner(id), goalRowFillLater(id), goalSettledRow(id), goalChip(id),
      budgetsTrendTrip(id), expenseFiltersBudget(id), presetRow(id), presetRowMoveUp(id), presetRowMoveDown(id), presetRowDelete(id),
      presetRowSwipeDelete(id), presetChip(id), expenseFormPresetChip(id), overviewDueConfirm(id),
    ]
  }

  static func rows(key text: String) -> [String] {
    [
      overviewCategory(text), overviewSpentTotal(text), overviewSpentComparison(text), overviewSpentShowAll(text), overviewSavingsBalance(text),
      savingsStanding(text), savingsPace(text), savingsLiveMonth(text), savingsBorrowing(text), savingsShowEarlier(text), goalsAddEmpty(text),
      expenseHistoryLine(text), expenseRefundLine(text), categoryRowMenu(text), categoryRowEssential(text),
      categoryRowDefault(text), subscriptionCollision(text),
      categoryRowArchive(text), goalFormSymbol(text), savingsMonth("EUR", text), expensesChip(text), expensesSection(text),
      expenseFiltersCurrency(text), expenseFiltersCategory(text), expenseFiltersKind(text), expensesMenuLink(text), expensesSort(text),
    ]
  }

  private static func key(_ id: UUID) -> String { id.uuidString.lowercased() }

  private static func key(_ text: String) -> String {
    text.lowercased().replacingOccurrences(of: ".", with: "-dot-").replacingOccurrences(of: "_", with: "-und-")
  }
}
