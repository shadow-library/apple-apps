import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// The owner's templates as cards by kind, what repeating ones made last, and the built-in ones to add.
struct TemplatesScreen: View {
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { TemplatesList(model: TemplatesModel(services: services, window: window)) }
}

private struct TemplatesList: View {
  @State private var model: TemplatesModel
  @State private var showsDeleted = false
  @State private var previewed: GalleryTemplate?

  init(model: TemplatesModel) {
    _model = State(initialValue: model)
  }

  var body: some View {
    Group {
      switch model.library.state {
      case .loading: ShadowLoading(Text("Loading templates", tableName: "Templates")).fillingSurface()
      case .failed(let error): failed(error)
      case .loaded(let library): loaded(library)
      }
    }
    .navigationTitle(Text("Templates", tableName: "Templates"))
    .searchable(text: $model.search, prompt: Text("Search templates", tableName: "Templates"))
    .shadowScreen(.pushed)
    .toolbar { toolbar }
    .task(id: model.observing) { await model.observe() }
    .sheet(item: $model.using) { use in TemplatePickerSheet(target: use.target, chosen: use.choice) }
    .sheet(item: $previewed) { template in GalleryPreviewSheet(template: template) { model.add(template, isConfirmed: true) } }
    // How many were deleted is not in the index, which is what the screen observes.
    .sheet(isPresented: $showsDeleted, onDismiss: { model.attempt += 1 }, content: { DeletedTemplatesSheet() })
    .modifier(RepeatingGalleryDialog(model: model))
    .modifier(
      BlockDeletionDialog(
        block: $model.deleting, useCount: model.deletingUses, confirmIdentifier: TemplatesAccessibilityID.cardDeleteConfirm,
        cancelIdentifier: TemplatesAccessibilityID.cardDeleteCancel
      ) { model.delete($0, isConfirmed: true) })
  }

  private func failed(_ error: PresentedError) -> some View {
    ShadowContentUnavailable(
      Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: TemplatesAccessibilityID.listFailed
    ) {
      Button {
        model.attempt += 1
      } label: {
        Text("Try Again", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.listTryAgain)
    }
    .fillingSurface()
  }

  private func loaded(_ library: TemplatesModel.Library) -> some View {
    let shown = ShownTemplates(library, matching: model)
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: Spacing.space8) {
        if shown.isEmpty {
          ShadowContentUnavailable(
            Text("No templates found", tableName: "Templates"), kind: .noResults, message: Text("Try other words.", tableName: "Templates"),
            identifier: TemplatesAccessibilityID.listNoResults)
        } else {
          if !shown.repeating.isEmpty { RepeatingTemplates(items: shown.repeating, today: model.services.day.today) }
          if library.isEmpty, model.words.isEmpty { empty }
          ForEach(shown.groups) { group in TemplateCards(group: group, model: model) }
          if !shown.gallery.isEmpty { GalleryCards(templates: shown.gallery, model: model) { previewed = $0 } }
        }
      }
      .padding(Spacing.space5)
      .frame(maxWidth: Self.maximumWidth, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
  }

  private static let maximumWidth: CGFloat = 1160

  private var empty: some View {
    ShadowCard {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        Text("No templates of your own yet", tableName: "Templates").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary)
        Text("A template is a page you can start from again and again. Make one here, save one from a page’s menu, or add a built-in one below.", tableName: "Templates")
          .shadowFont(.subheadline)
          .foregroundStyle(ShadowColor.textSecondary)
        Button {
          model.create(.page)
        } label: {
          Text("New Page Template", tableName: "Templates")
        }
        .buttonStyle(.shadowTinted)
        .accessibilityIdentifier(TemplatesAccessibilityID.listEmptyNew)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Menu {
        Group {
          newButton(.page, Text("New Page Template", tableName: "Templates"), TemplatesAccessibilityID.listNewPage)
          newButton(.database, Text("New Database Template", tableName: "Templates"), TemplatesAccessibilityID.listNewDatabase)
          newButton(.block, Text("New Reusable Block", tableName: "Templates"), TemplatesAccessibilityID.listNewBlock)
        }
        .shadowMenuContent()
      } label: {
        Label(title: { Text("New Template", tableName: "Templates") }, icon: { Image(systemName: "plus") })
      }
      .shadowBarItem()
      .accessibilityIdentifier(TemplatesAccessibilityID.listNew)
    }
    if model.library.state.value?.deletedCount ?? 0 > 0 {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Button {
            showsDeleted = true
          } label: {
            Label(title: { Text("Recently Deleted…", tableName: "Templates") }, icon: { Image(systemName: "trash") })
          }
          .accessibilityIdentifier(TemplatesAccessibilityID.listDeleted)
          .shadowMenuContent()
        } label: {
          Label(title: { Text("More", tableName: "Templates") }, icon: { Image(systemName: "ellipsis") })
        }
        .shadowBarItem()
        .accessibilityIdentifier(TemplatesAccessibilityID.listMore)
      }
    }
  }

  private func newButton(_ variant: TemplateVariant, _ title: Text, _ identifier: String) -> some View {
    Button {
      model.create(variant)
    } label: {
      Label(title: { title }, icon: { Image(systemName: variant.systemImage) })
    }
    .accessibilityIdentifier(identifier)
  }
}

/// What the search leaves of the screen.
private struct ShownTemplates {
  let repeating: [RecurringPages.Item]
  let groups: [TemplateGroup]
  let gallery: [GalleryTemplate]

  var isEmpty: Bool { repeating.isEmpty && groups.isEmpty && gallery.isEmpty }

  init(_ library: TemplatesModel.Library, matching model: TemplatesModel) {
    repeating = library.repeating.filter { model.matches($0.template) }
    let own: [(TemplateGroup.Kind, [TemplateSummary])] =
      [
        (.pages, library.templates.filter { $0.variant == .page || $0.variant == nil }), (.databases, library.templates.filter { $0.variant == .database }),
        (.blocks, library.templates.filter { $0.variant == .block }),
      ] + library.rows.map { (.rows($0.database, usual: $0.usual), $0.templates) }
    groups = own.compactMap { kind, templates in
      let found = templates.filter(model.matches)
      return found.isEmpty ? nil : TemplateGroup(kind: kind, templates: found, order: templates.map(\.id))
    }
    gallery = GalleryTemplate.allCases.filter { TemplateEntry($0).matches(model.words) }
  }
}

struct TemplateGroup: Identifiable {
  enum Kind: Hashable {
    case pages, databases, blocks
    case rows(PageSummary, usual: TemplateID?)
  }

  let kind: Kind
  let templates: [TemplateSummary]
  /// The whole group's order, also while a search leaves some of it out.
  let order: [TemplateID]

  var id: String {
    switch kind {
    case .pages: "pages"
    case .databases: "databases"
    case .blocks: "blocks"
    case .rows(let database, _): database.id.text
    }
  }

  var title: Text {
    switch kind {
    case .pages: Text("Pages", tableName: "Templates")
    case .databases: Text("Databases", tableName: "Templates")
    case .blocks: Text("Reusable blocks", tableName: "Templates")
    case .rows(let database, _): Text("Rows of \(TemplateWords.pageTitle(database.title))", tableName: "Templates")
    }
  }
}

/// Asks before a built-in template that makes pages by itself is added, and says what it does.
private struct RepeatingGalleryDialog: ViewModifier {
  @Bindable var model: TemplatesModel

  func body(content: Content) -> some View {
    content.shadowAlert(
      Text("Add a template that repeats?", tableName: "Templates"), isPresented: Binding(get: { model.isAdding != nil }, set: { if !$0 { model.isAdding = nil } }),
      presenting: model.isAdding
    ) { template in
      Button {
        model.add(template, isConfirmed: true)
      } label: {
        Text("Add Template", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatingAdd)
      Button(role: .cancel) {
      } label: {
        Text("Cancel", tableName: "Templates")
      }
      .shadowDialogCancelAction()
      .accessibilityIdentifier(TemplatesAccessibilityID.repeatingCancel)
    } message: { template in
      Text("\(template.name) adds a Journal folder at the top of your workspace and makes a page in it every day, starting today.", tableName: "Templates")
    }
  }
}
