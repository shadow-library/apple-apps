import FolioCore
import Foundation
import Observation
import ShadowDesignSystem
import SwiftUI

/// One screen of the settings of a view, a property or the database. They lie on top of one another in a single popover or sheet.
nonisolated enum PanelPage: Hashable {
  case options
  case views
  case icon
  case layout
  case filter
  /// What a condition of the filter compares with, chosen from a list.
  case operand(UUID)
  case sort
  case group
  case properties
  case newProperty
  case field(FieldKey)
  case type(PropertyID)
  case currency(PropertyID)
  case choices(PropertyID)
  case option(OptionID, of: PropertyID)
  case mergeOption(OptionID, of: PropertyID)
  case relatedDatabase(PropertyID)
  case formula(PropertyID)
  case formulaHelp
  case templates
  case deleted

  var width: CGFloat {
    switch self {
    case .filter, .operand: 420
    case .formula, .formulaHelp: 480
    default: 340
    }
  }

  var height: CGFloat {
    switch self {
    case .formula, .formulaHelp: 520
    case .sort, .layout, .group: 380
    default: 460
    }
  }
}

@MainActor
@Observable
final class PanelPath {
  private(set) var pages: [PanelPage]
  let filter: FilterEditing
  /// Kept while its help is read, and finished once its page has been left.
  private(set) var formula: FormulaEditing?

  init(_ root: PanelPage, model: DatabaseModel) {
    pages = [root]
    filter = FilterEditing(model)
  }

  var current: PanelPage { pages.last ?? .options }
  var canGoBack: Bool { pages.count > 1 }

  func edit(_ formula: FormulaEditing) { self.formula = formula }

  /// Writes what is still being typed; without `closing` only for pages that are no longer in the path.
  func settle(closing: Bool = false) {
    if closing { filter.flush() }
    guard let formula, closing || !pages.contains(.formula(formula.property)) else { return }
    self.formula = nil
    formula.finish()
  }

  func push(_ page: PanelPage) { if current != page { pages.append(page) } }
  func pop() { if canGoBack { pages.removeLast() } }

  /// Puts a page in place of the one on screen, as when a choice leads on to what it made.
  func replace(with page: PanelPage) { pages[pages.count - 1] = page }

  /// Leaves the pages of something that is gone.
  func leave(_ page: PanelPage) {
    guard let index = pages.firstIndex(of: page), index > 0 else { return }
    pages.removeSubrange(index...)
  }
}

/// The settings of a view, a property or the database, from any page on.
struct DatabasePanel: View {
  let model: DatabaseModel
  /// For a panel that has to bring its own way out, not knowing whether a popover or a sheet shows it.
  let done: (() -> Void)?
  @State private var path: PanelPath
  @Environment(\.isInDatabasePopover) private var isInPopover
  @Environment(\.dismiss) private var dismiss

  init(model: DatabaseModel, root: PanelPage, done: (() -> Void)? = nil) {
    self.model = model
    self.done = done
    _path = State(initialValue: PanelPath(root, model: model))
  }

  var body: some View {
    VStack(spacing: 0) {
      if isInPopover || done != nil || path.canGoBack { header }
      if let snapshot = model.snapshot {
        if model.isLocked, path.current.changesSetup { LockedNote(model: model) }
        page(snapshot).environment(path)
      } else {
        ShadowLoading(Text("Loading", tableName: "Database"))
      }
    }
    .shadowFont(.body)
    .frame(width: isInPopover ? path.current.width : nil, height: isInPopover ? height : nil)
    .frame(idealWidth: path.current.width, maxWidth: .infinity, idealHeight: height, maxHeight: .infinity, alignment: .top)
    .shadowAnimation(.fast, value: path.pages)
    .onChange(of: model.isGone) { if model.isGone { dismiss() } }
    .onChange(of: path.pages) { path.settle() }
    .onDisappear { path.settle(closing: true) }
  }

  /// Lower while there is little to list yet.
  private var height: CGFloat {
    switch path.current {
    case .filter where path.filter[.view].isEmpty && path.filter[.trial].isEmpty: 220
    case .views: min(88 + CGFloat(model.snapshot?.views.count ?? 1) * 28, path.current.height)
    case .sort: min(108 + CGFloat(max(model.view?.sorts.count ?? 0, 1)) * 32, path.current.height)
    case .group where model.snapshot?.grouping == nil: 160
    default: path.current.height
    }
  }

  private var header: some View {
    HStack(spacing: Spacing.space1) {
      if path.canGoBack {
        IconButton(title: Text("Back", tableName: "Database"), systemImage: "chevron.backward", identifier: DatabaseAccessibilityID.panelBack) { path.pop() }
      }
      title.shadowFont(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      if let done {
        Button(action: done) { Text("Done", tableName: "Database") }
          .buttonStyle(.shadowPlain)
          .accessibilityIdentifier(DatabaseAccessibilityID.panelDone)
      }
    }
    .foregroundStyle(ShadowColor.textPrimary)
    .padding(.leading, path.canGoBack ? Spacing.space2 : Spacing.space5)
    .padding(.trailing, Spacing.space2)
    .padding(.top, isInPopover || done != nil ? Spacing.space3 : 0)
    .padding(.bottom, Spacing.space1)
  }

  private var title: Text { path.current.title(in: model.snapshot) }

  @ViewBuilder
  private func page(_ snapshot: DatabaseSnapshot) -> some View {
    switch path.current {
    case .options: OptionsPage(model: model, snapshot: snapshot)
    case .views: ViewsPage(model: model, snapshot: snapshot)
    case .icon: ViewIconPage(model: model, snapshot: snapshot)
    case .layout: LayoutPage(model: model, snapshot: snapshot)
    case .filter: FilterPage(model: model, snapshot: snapshot, editing: path.filter)
    case .operand(let item): FilterOperandPage(model: model, snapshot: snapshot, editing: path.filter, item: item).id(item)
    case .sort: SortPage(model: model, snapshot: snapshot)
    case .group: GroupPage(model: model, snapshot: snapshot)
    case .properties: PropertiesPage(model: model, snapshot: snapshot)
    case .newProperty: NewPropertyPage(model: model, snapshot: snapshot)
    case .field(let key): FieldPage(model: model, snapshot: snapshot, key: key).id(key)
    case .type(let property): PropertyTypePage(model: model, snapshot: snapshot, property: property)
    case .currency(let property): CurrencyPage(model: model, snapshot: snapshot, property: property)
    case .choices(let property): ChoicesPage(model: model, snapshot: snapshot, property: property)
    case .option(let option, let property): OptionPage(model: model, snapshot: snapshot, option: option, property: property).id(option)
    case .mergeOption(let option, let property): MergeOptionPage(model: model, snapshot: snapshot, option: option, property: property)
    case .relatedDatabase(let property): RelatedDatabasePage(model: model, property: property)
    case .formula(let property): FormulaPage(model: model, snapshot: snapshot, property: property).id(property)
    case .formulaHelp: FormulaHelpPage()
    case .templates: RowTemplatesPage(model: model)
    case .deleted: DeletedPage(model: model)
    }
  }
}

extension PanelPage {
  func title(in snapshot: DatabaseSnapshot?) -> Text {
    switch self {
    case .options: Text("View Options", tableName: "Database")
    case .views: Text("Views", tableName: "Database")
    case .icon: Text("Icon", tableName: "Database")
    case .layout: Text("Layout", tableName: "Database")
    case .filter, .operand: Text("Filters", tableName: "Database")
    case .sort: Text("Sort", tableName: "Database")
    case .group: Text("Groups", tableName: "Database")
    case .properties: Text("Properties", tableName: "Database")
    case .newProperty: Text("New Property", tableName: "Database")
    case .field(let key): Text(verbatim: snapshot?.field(key).map(DatabaseWords.name) ?? "")
    case .type: Text("Property Type", tableName: "Database")
    case .currency: Text("Currency", tableName: "Database")
    case .choices: Text("Options", tableName: "Database")
    case .option(let option, _): Text(verbatim: snapshot?.lookup.option(option)?.name ?? "")
    case .mergeOption: Text("Merge Into", tableName: "Database")
    case .relatedDatabase: Text("Related Database", tableName: "Database")
    case .formula: Text("Formula", tableName: "Database")
    case .formulaHelp: Text("Formula Reference", tableName: "Database")
    case .templates: Text("Row Templates", tableName: "Database")
    case .deleted: Text("Recently Deleted", tableName: "Database")
    }
  }

  /// Whether a locked database keeps what the page is about as it is.
  var changesSetup: Bool {
    switch self {
    case .filter, .operand, .formulaHelp, .templates: false
    default: true
    }
  }
}

/// Says why nothing here can be changed, with the way out of it.
struct LockedNote: View {
  let model: DatabaseModel

  var body: some View {
    HStack(spacing: Spacing.space2) {
      Image(systemName: "lock").foregroundStyle(ShadowColor.textSecondary)
      Text("This database is locked", tableName: "Database").foregroundStyle(ShadowColor.textSecondary)
      Spacer(minLength: 0)
      Button {
        model.setLocked(false)
      } label: {
        Text("Unlock", tableName: "Database")
      }
      .buttonStyle(.shadowPlain)
      .accessibilityIdentifier(DatabaseAccessibilityID.unlock)
    }
    .padding(.horizontal, Spacing.space5)
    .padding(.vertical, Spacing.space1)
  }
}

extension View {
  /// The panel for a button: a popover where there is width, else a sheet.
  func databasePanel(_ root: PanelPage, model: DatabaseModel, isPresented: Binding<Bool>) -> some View {
    modifier(DatabasePanelPresenter(isPresented: isPresented, root: root, model: model))
  }
}

private struct DatabasePanelPresenter: ViewModifier {
  @Binding var isPresented: Bool
  let root: PanelPage
  let model: DatabaseModel

  func body(content: Content) -> some View {
    content.databasePopover(
      isPresented: $isPresented, title: root.title(in: model.snapshot), closeIdentifier: DatabaseAccessibilityID.panelDone, width: nil, sheetStyle: .partial
    ) {
      DatabasePanel(model: model, root: root)
    }
    .iconPictures()
  }
}
