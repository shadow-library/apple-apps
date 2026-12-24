import AccrueCore
import Foundation
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct CategoriesView: View {
  @State private var model: CategoriesModel
  @State private var naming: CategoryNaming?
  @State private var isNaming = false
  @State private var name = ""
  @Environment(\.locale) private var locale

  init(context: AccrueScreenContext) {
    _model = State(initialValue: CategoriesModel(context: context))
  }

  var body: some View {
    MoneyLoadState(model.overview.state) { snapshot in
      content(snapshot.overview)
    }
    .navigationTitle(Text("Categories", tableName: "Money"))
    .shadowSubtitle(subtitle)
    .toolbar {
      ToolbarItem {
        Button {
          ask(.add)
        } label: {
          Label(title: { Text("Add Category", tableName: "Money") }, icon: { Image(systemName: "plus") })
        }
        .disabled(model.overview.state.value == nil)
        .shadowBarItem()
        .accessibilityIdentifier(MoneyAccessibilityID.categoriesAdd)
      }
    }
    .shadowAlert(naming?.title ?? Text(verbatim: ""), isPresented: $isNaming, presenting: naming) { naming in
      TextField(text: $name, prompt: Text("Pets, gifts, travel…", tableName: "Money").shadowPrompt()) { Text("Name", tableName: "Money") }
        .accessibilityIdentifier(MoneyAccessibilityID.categoryNameField)
      Button {
        let name = name
        Task { await model.save(name, for: naming) }
      } label: {
        Text("Save", tableName: "Money")
      }
      .shadowDialogDefaultAction()
      .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      .accessibilityIdentifier(MoneyAccessibilityID.categoryNameSave)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Money")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(MoneyAccessibilityID.categoryNameCancel)
    }
    .shadowScreen(.pushed)
    .sectionTask { [model] in await model.run() }
  }

  private func ask(_ naming: CategoryNaming) {
    if case .rename(_, let current) = naming { name = current } else { name = "" }
    self.naming = naming
    isNaming = true
  }

  private var subtitle: Text {
    guard let overview = model.overview.state.value?.overview else { return Text(verbatim: "") }
    let archived = overview.categories.count(where: \.isArchived)
    return Text("\(overview.categories.count) categories · \(archived) archived", tableName: "Money")
  }

  private func content(_ overview: CategoriesOverview) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if let failure = model.failure {
          ShadowCallout(
            Text(verbatim: failure.headline), message: failure.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: MoneyAccessibilityID.categoriesFailure)
        } else if let notice = model.notice {
          ShadowCallout(Text(verbatim: notice), intent: .success, identifier: MoneyAccessibilityID.categoriesNotice)
        }
        ShadowAdaptiveColumns(minColumnWidth: MoneyLayout.columnMinWidth) {
          MoneyCard(Text("Every category", tableName: "Money")) {
            ForEach(overview.categories, id: \.key) { entry in
              row(entry)
            }
          }
          MoneyCard(Text("Essentials", tableName: "Money")) {
            MoneyProse(
              Text(
                "A goal’s tips never suggest spending less on an essential category. Groceries, transport, bills, health and home are essential unless you say otherwise; mark any category from its menu.",
                tableName: "Money"))
          }
          MoneyCard(Text("Archive safely", tableName: "Money")) {
            MoneyProse(Text("Archiving hides a category from new entries. Its past expenses keep it, and your totals keep counting them.", tableName: "Money"))
          }
          if let uncategorised = MoneyBook.uncategorised, model.count(of: uncategorised) > 0 {
            MoneyCard(Text("Uncategorized", tableName: "Money")) {
              MoneyProse(Text(verbatim: uncategorisedText(uncategorised)))
              NavigationLink(value: AccrueRoute.money(.expenses(uncategorisedScope(uncategorised)))) { Text("Categorize Now", tableName: "Money") }
                .accessibilityIdentifier(MoneyAccessibilityID.categoriesCategoriseNow)
            }
          }
        }
      }
      .padding(Spacing.space4)
      .frame(maxWidth: .infinity)
    }
  }

  private func row(_ entry: CategoryEntry) -> some View {
    let name = MoneyLabels.categoryName(entry.key, label: entry.label)
    let logged = model.count(of: entry.key)
    let count = logged > 0 ? String(localized: "\(logged) this month", table: "Money") : nil
    let caption = [entry.isArchived ? String(localized: "Archived", table: "Money") : nil, count, CategoryCopy.essential(entry)].compactMap(\.self)
    return ShadowListRow(
      title: Text(verbatim: name), subtitle: MoneyLabels.categoryHint(entry.key).map { Text(verbatim: $0) },
      caption: caption.isEmpty ? nil : Text(verbatim: caption.joined(separator: " · "))
    ) {
      ShadowSymbolTile(systemImage: MoneyLabels.categorySymbol(entry.key), tint: entry.isArchived ? .neutral : .accent)
    } trailing: {
      HStack(spacing: Spacing.space2) {
        VStack(alignment: .trailing, spacing: Spacing.space05) {
          ForEach(model.amounts(of: entry.key, locale: locale), id: \.self) { amount in Text(verbatim: amount).shadowFont(.subheadline).monospacedDigit() }
        }
        if !entry.isPermanent || CategoryCopy.offersEssential(entry) {
          Menu {
            Group {
              if !MoneyBook.builtInCategories.contains(entry.key) {
                Button {
                  ask(.rename(entry.key, from: name))
                } label: {
                  Text("Rename…", tableName: "Money")
                }
                .accessibilityIdentifier(MoneyAccessibilityID.categoryRowRename(entry.key.key))
              }
              if CategoryCopy.offersEssential(entry) {
                Toggle(isOn: Binding(get: { entry.essential.isEssential }, set: { essential in Task { await model.setEssential(entry.key, essential) } })) {
                  Text("Essential", tableName: "Money")
                }
                .accessibilityIdentifier(MoneyAccessibilityID.categoryRowEssential(entry.key.key))
                if case .byOwner = entry.essential {
                  Button {
                    Task { await model.setEssential(entry.key, nil) }
                  } label: {
                    Text("Use the Default", tableName: "Money")
                  }
                  .accessibilityIdentifier(MoneyAccessibilityID.categoryRowDefault(entry.key.key))
                }
              }
              if !entry.isPermanent {
                Button {
                  Task { await model.setArchived(entry.key, !entry.isArchived) }
                } label: {
                  entry.isArchived ? Text("Restore", tableName: "Money") : Text("Archive", tableName: "Money")
                }
                .accessibilityIdentifier(MoneyAccessibilityID.categoryRowArchive(entry.key.key))
              }
            }
            .shadowMenuContent()
          } label: {
            Image(systemName: "ellipsis.circle").frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget).contentShape(Rectangle())
          }
          .menuIndicator(.hidden)
          .accessibilityLabel(Text("Actions for \(name)", tableName: "Money"))
          .accessibilityIdentifier(MoneyAccessibilityID.categoryRowMenu(entry.key.key))
          .disabled(model.working.contains(entry.key))
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(MoneyAccessibilityID.categoryRowEssentialState(entry.key.key, CategoryCopy.essentialState(entry)))
  }

  private func uncategorisedScope(_ key: CategoryKey) -> ExpenseListScope {
    let month = model.overview.state.value?.month.map(ExpenseDates.span) ?? .any
    return ExpenseListScope(filter: ExpenseFilter(dates: month, categories: [key]))
  }

  private func uncategorisedText(_ key: CategoryKey) -> String {
    let total = model.amounts(of: key, locale: locale).formatted(.list(type: .and).locale(locale))
    return String(
      localized: "\(model.count(of: key)) expenses, \(total) this month. Categorizing them takes about twenty seconds.", table: "Money")
  }
}

enum CategoryNaming: Hashable {
  case add
  case rename(CategoryKey, from: String)

  fileprivate var title: Text {
    switch self {
    case .add: Text("Add Category", tableName: "Money")
    case .rename(_, let name): Text("Rename “\(name)”", tableName: "Money")
    }
  }
}

/// Whether a category counts as essential, in the row's caption.
enum CategoryCopy {
  static func offersEssential(_ entry: CategoryEntry) -> Bool {
    entry.key != MoneyBook.uncategorised
  }

  /// The state `essential(_:)` words, for the row's identifier; a Mac menu toggle exposes no checkmark to read.
  static func essentialState(_ entry: CategoryEntry) -> String {
    switch entry.essential {
    case .byOwner(true): "essential"
    case .byDefault(true): "essential-by-default"
    case .byOwner(false), .byDefault(false): "not-essential"
    }
  }

  static func essential(_ entry: CategoryEntry) -> String? {
    switch entry.essential {
    case .byOwner(true): String(localized: "Essential", table: "Money")
    case .byDefault(true): String(localized: "Essential by default", table: "Money")
    case .byOwner(false), .byDefault(false): nil
    }
  }
}
