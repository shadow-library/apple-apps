import AccrueCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// Instructions to hand an AI agent, then its file's review, the import and a way back.
struct ExpenseImportView: View {
  @State private var model: ExpenseImportModel

  init(context: AccrueScreenContext) {
    _model = State(initialValue: ExpenseImportModel(context: context))
  }

  var body: some View {
    List {
      switch model.stage {
      case .start, .reading, .refused:
        ImportGuideSection(model: model)
        ImportFileSection(model: model)
      case .reviewing:
        if let review = model.review { ImportReviewSections(model: model, review: review) }
      case .done(let result):
        ImportDoneSection(model: model, result: result)
      case .undone:
        Section {
          ShadowCallout(Text("The import was undone. Its expenses are gone.", tableName: "Import"), intent: .success, identifier: ImportAccessibilityID.doneUndone)
          AnotherFileButton(model: model, id: ImportAccessibilityID.doneAnotherFile)
        }
      }
    }
    .navigationTitle(Text("Import Expenses", tableName: "Import"))
    .shadowScreen(.pushed)
    .task { await model.loadGuide() }
    .expenseImportPicker(model)
  }
}

private struct ImportGuideSection: View {
  let model: ExpenseImportModel
  @State private var copied = false

  var body: some View {
    Section {
      Text(
        "Give these instructions to an AI agent such as Claude or Codex, together with your bank statements. It writes one file with your expenses for you to choose below.",
        tableName: "Import"
      )
      .shadowFont(.subheadline)
      if let failure = model.guideFailure {
        ShadowValidationMessage(failure.text, identifier: ImportAccessibilityID.guideFailed)
      }
      Button {
        guard let guide = model.guide else { return }
        Pasteboard.copy(guide)
        copied = true
      } label: {
        CopyLabel(title: Text("Copy Instructions", tableName: "Import"), copied: copied)
      }
      .disabled(model.guide == nil)
      .accessibilityIdentifier(ImportAccessibilityID.guideCopy)
      if let guide = model.guide {
        ShareLink(item: guide) {
          Label(title: { Text("Share Instructions…", tableName: "Import") }, icon: { Image(systemName: "square.and.arrow.up") })
        }
        .accessibilityIdentifier(ImportAccessibilityID.guideShare)
      }
    } header: {
      Text("1. Ask your agent", tableName: "Import").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text(
        "The instructions name your budgets’ currencies and your categories. Your statements go only to the agent you choose, under its own terms, so remove anything you don’t want it to see.",
        tableName: "Import"
      ).listFooter()
    }
  }
}

private struct ImportFileSection: View {
  let model: ExpenseImportModel

  var body: some View {
    Section {
      if case .refused(let error) = model.stage {
        ShadowCallout(
          Text(verbatim: error.headline), message: error.detail.map { Text(verbatim: $0) }, intent: .warning, identifier: ImportAccessibilityID.fileFailed)
      }
      if model.stage == .reading {
        HStack(spacing: Spacing.space3) {
          ProgressView()
          Text("Reading the file.", tableName: "Import")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(ImportAccessibilityID.fileReading)
      } else {
        Button {
          model.isPicking = true
        } label: {
          Text("Choose File…", tableName: "Import")
        }
        .buttonStyle(.shadowFilled)
        .accessibilityIdentifier(ImportAccessibilityID.fileChoose)
      }
    } header: {
      Text("2. Choose the file it wrote", tableName: "Import").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text("You see what it holds before anything is added, and you can undo the import.", tableName: "Import").listFooter()
    }
  }
}

private struct ImportReviewSections: View {
  private static let shownProblems = 10

  let model: ExpenseImportModel
  let review: ExpenseImportReview
  @State private var copied = false
  @Environment(\.locale) private var locale

  var body: some View {
    summary
    if !review.plan.currenciesNeedingBudget.isEmpty { newBudgets }
    if hasRepeats { repeats }
    if !review.plan.problems.isEmpty { problems }
  }

  private var summary: some View {
    Section {
      if let failure = model.failure { ShadowValidationMessage(failure.text, identifier: ImportAccessibilityID.reviewFailed) }
      if review.count == 0 {
        Text("Nothing in this file is selected to import.", tableName: "Import").accessibilityIdentifier(ImportAccessibilityID.reviewNothing)
      }
      ForEach(review.totals) { total in
        LabeledContent {
          Text(verbatim: MoneyText.formatted(total.totalMinor, total.currency, locale: locale)).monospacedDigit().foregroundStyle(ShadowColor.textSecondary)
        } label: {
          Text("\(total.count) expenses", tableName: "Import")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(ImportAccessibilityID.reviewTotal(total.currency.code))
      }
      if let days = review.days {
        LabeledContent {
          Text(verbatim: ImportCopy.days(days, locale: locale)).foregroundStyle(ShadowColor.textSecondary)
        } label: {
          Text("Dates", tableName: "Import")
        }
      }
      if review.uncategorized > 0 {
        note(
          Text("\(review.uncategorized) expenses name a category you don’t have, so they go in Uncategorized.", tableName: "Import"),
          id: ImportAccessibilityID.reviewUncategorized)
      }
      if review.inClosedPeriods > 0 {
        note(
          Text("\(review.inClosedPeriods) expenses fall in months that are already closed. They are added, but what those months saved stays as it was.", tableName: "Import"),
          id: ImportAccessibilityID.reviewClosed)
      }
      Button {
        Task { await model.importExpenses() }
      } label: {
        Text("Import \(review.count) Expenses", tableName: "Import")
      }
      .buttonStyle(.shadowFilled)
      .shadowLoading(model.isWriting)
      .disabled(!model.canImport)
      .accessibilityIdentifier(ImportAccessibilityID.reviewImport)
      AnotherFileButton(model: model, id: ImportAccessibilityID.reviewAnotherFile)
    } header: {
      Text("Ready to import", tableName: "Import").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text(verbatim: review.name).listFooter().accessibilityIdentifier(ImportAccessibilityID.reviewName)
    }
  }

  private var newBudgets: some View {
    Section {
      ForEach(review.plan.currenciesNeedingBudget, id: \.self) { currency in
        Toggle(isOn: includes(currency)) {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("Add a \(currency.code) budget", tableName: "Import")
            Text("\(review.waiting(for: currency)) expenses need it", tableName: "Import").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(ImportAccessibilityID.reviewBudget(currency.code))
      }
      if review.withoutBudget > 0 {
        note(Text("\(review.withoutBudget) expenses are left out, because no budget counts their currency.", tableName: "Import"), id: ImportAccessibilityID.reviewWithoutBudget)
      }
    } header: {
      Text("New budgets", tableName: "Import").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text("A new budget is monthly and starts without a limit. Set one in Budgets.", tableName: "Import").listFooter()
    }
  }

  private var hasRepeats: Bool {
    [ExpenseImportStatus.alreadyImported, .possibleDuplicate, .deletedBefore].contains { review.plan.count($0) > 0 }
  }

  private var repeats: some View {
    Section {
      let duplicates = review.plan.count(.possibleDuplicate)
      if duplicates > 0 {
        Toggle(isOn: choice(\.includesPossibleDuplicates)) {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("Import \(duplicates) possible duplicates", tableName: "Import")
            Text("You already have an expense with the same date and amount.", tableName: "Import").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(ImportAccessibilityID.reviewDuplicates)
      }
      let deleted = review.plan.count(.deletedBefore)
      if deleted > 0 {
        Toggle(isOn: choice(\.includesDeleted)) {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("Bring back \(deleted) deleted expenses", tableName: "Import")
            Text("You imported them before and deleted them since.", tableName: "Import").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
          }
        }
        .accessibilityIdentifier(ImportAccessibilityID.reviewDeleted)
      }
      let imported = review.plan.count(.alreadyImported)
      if imported > 0 {
        note(Text("\(imported) expenses were imported before and are skipped.", tableName: "Import"), id: ImportAccessibilityID.reviewAlreadyImported)
      }
    } header: {
      Text("Already here", tableName: "Import").foregroundStyle(ShadowColor.textSecondary)
    }
  }

  private var problems: some View {
    Section {
      Text("\(review.plan.problems.count) expenses can’t be read and are left out.", tableName: "Import").accessibilityIdentifier(ImportAccessibilityID.reviewProblems)
      ForEach(review.plan.problems.prefix(Self.shownProblems)) { problem in
        VStack(alignment: .leading, spacing: Spacing.space05) {
          Text("Expense \(problem.position)", tableName: "Import").shadowFont(.subheadline)
          Text(verbatim: ImportCopy.problem(problem, locale: locale)).shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
      }
      let more = review.plan.problems.count - Self.shownProblems
      if more > 0 { Text("And \(more) more", tableName: "Import").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary) }
      Button {
        Pasteboard.copy(ExpenseImportGuide.corrections(review.plan.problems))
        copied = true
      } label: {
        CopyLabel(title: Text("Copy Problems for Your Agent", tableName: "Import"), copied: copied)
      }
      .accessibilityIdentifier(ImportAccessibilityID.reviewCopyProblems)
    } header: {
      Text("Left out", tableName: "Import").foregroundStyle(ShadowColor.textSecondary)
    } footer: {
      Text("You can import the rest now. Importing the corrected file later adds only what is missing.", tableName: "Import").listFooter()
    }
  }

  private func note(_ text: Text, id: String) -> some View {
    text.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier(id)
  }

  private func includes(_ currency: CurrencyCode) -> Binding<Bool> {
    Binding {
      review.choices.newBudgets.contains(currency)
    } set: { isOn in
      if isOn { model.review?.choices.newBudgets.insert(currency) } else { model.review?.choices.newBudgets.remove(currency) }
    }
  }

  /// Written through the optional: `Binding($model.review)` traps when the import clears the review under these rows.
  private func choice(_ path: WritableKeyPath<ExpenseImportChoices, Bool>) -> Binding<Bool> {
    Binding {
      review.choices[keyPath: path]
    } set: { isOn in
      model.review?.choices[keyPath: path] = isOn
    }
  }
}

private struct ImportDoneSection: View {
  let model: ExpenseImportModel
  let result: ExpenseImportResult
  @State private var isConfirmingUndo = false
  @Environment(AccrueNavigator.self) private var navigator: AccrueNavigator?

  var body: some View {
    Section {
      if let failure = model.failure { ShadowValidationMessage(failure.text, identifier: ImportAccessibilityID.reviewFailed) }
      ShadowCallout(Text(verbatim: ImportCopy.done(result)), intent: .success, identifier: ImportAccessibilityID.doneSummary)
      Button {
        navigator?.open(.expenses)
      } label: {
        Text("View Expenses", tableName: "Import")
      }
      .buttonStyle(.shadowFilled)
      .accessibilityIdentifier(ImportAccessibilityID.doneViewExpenses)
      AnotherFileButton(model: model, id: ImportAccessibilityID.doneAnotherFile)
      Button(role: .destructive) {
        isConfirmingUndo = true
      } label: {
        Text("Undo Import", tableName: "Import").dangerLabel()
      }
      .disabled(model.isWriting)
      .accessibilityIdentifier(ImportAccessibilityID.doneUndo)
      .shadowConfirmationDialog(Text("Undo this import?", tableName: "Import"), isPresented: $isConfirmingUndo, titleVisibility: .visible) {
        Button(role: .destructive) {
          Task { await model.undo(result) }
        } label: {
          Text("Undo Import", tableName: "Import")
        }
        .shadowDestructiveDialogAction()
        .accessibilityIdentifier(ImportAccessibilityID.doneUndoConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "Import")
        }
        .shadowDialogCancelAction()
        .accessibilityIdentifier(ImportAccessibilityID.doneUndoCancel)
      } message: {
        Text("Deletes the \(result.expenses.count) expenses it added, and any budget it added that nothing else uses.", tableName: "Import")
      }
    } footer: {
      Text("Undo is offered until you leave this screen.", tableName: "Import").listFooter()
    }
  }
}

private struct AnotherFileButton: View {
  let model: ExpenseImportModel
  let id: String

  var body: some View {
    Button {
      model.startOver()
    } label: {
      Text("Choose Another File", tableName: "Import")
    }
    .disabled(model.isWriting)
    .accessibilityIdentifier(id)
  }
}

private struct CopyLabel: View {
  let title: Text
  let copied: Bool

  var body: some View {
    Label {
      copied ? Text("Copied", tableName: "Import") : title
    } icon: {
      Image(systemName: copied ? "checkmark" : "doc.on.doc")
    }
  }
}

private enum Pasteboard {
  static func copy(_ text: String) {
    #if canImport(UIKit)
      UIPasteboard.general.string = text
    #else
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    #endif
  }
}

#Preview {
  if let context = try? AccrueScreenContext.inMemory() {
    NavigationStack {
      ExpenseImportView(context: context)
    }
    .shadowTheme()
  }
}
