import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// A template: its content in the real editor, everything else about it beside that, and what it makes.
struct TemplateScreen: View {
  let template: TemplateID
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View { TemplateEditor(model: TemplateModel(id: template, services: services, window: window)) }
}

private struct TemplateEditor: View {
  @State private var model: TemplateModel
  @State private var width: CGFloat = 0
  @State private var isUsing = false
  @State private var deleting: TemplateRecord?

  private static let splitWidth: CGFloat = 780

  init(model: TemplateModel) {
    _model = State(initialValue: model)
  }

  var body: some View {
    Group {
      switch model.observer.state {
      case .loading: ShadowLoading(Text("Loading the template", tableName: "Templates")).fillingSurface()
      case .failed(let error): failed(error)
      case .loaded(.gone(let canRestore)): gone(canRestore)
      case .loaded(.waiting(let name)): waiting(name)
      case .loaded(.shown(let shown)): editor(shown)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .navigationTitle(title)
    .shadowScreen(.pushed)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    .toolbar { toolbar }
    .task(id: model.observing) { await model.observe() }
    .sheet(isPresented: $isUsing) {
      if let shown { TemplatePickerSheet(target: .newPage(shown.template.database.map { .database($0) } ?? .workspace), chosen: .own(shown.template.id)) }
    }
    .modifier(
      BlockDeletionDialog(
        block: $deleting, useCount: model.uses.count, confirmIdentifier: TemplatesAccessibilityID.editorDeleteConfirm,
        cancelIdentifier: TemplatesAccessibilityID.editorDeleteCancel, delete: model.delete))
  }

  private var shown: TemplateModel.Shown? { if case .loaded(.shown(let shown)) = model.observer.state { shown } else { nil } }
  private var title: Text { shown.map { Text(verbatim: TemplateWords.name($0.template.name)) } ?? Text("Template", tableName: "Templates") }
  private var splits: Bool { width >= Self.splitWidth }
  /// Beside the setup there is nothing to switch to it for.
  private var mode: TemplateModel.Mode { splits && model.mode == .setup ? .content : model.mode }

  private func editor(_ shown: TemplateModel.Shown) -> some View {
    #if os(macOS)
      panes(shown).background(ShadowColor.surfaceApp)
    #else
      VStack(spacing: 0) {
        modes
          .frame(maxWidth: 420)
          .padding(.horizontal, Spacing.space4)
          .padding(.vertical, Spacing.space2)
          .frame(maxWidth: .infinity)
        Divider()
        panes(shown)
      }
      .background(ShadowColor.surfaceApp)
    #endif
  }

  private func panes(_ shown: TemplateModel.Shown) -> some View {
    HStack(spacing: 0) {
      main(shown).frame(maxWidth: .infinity, maxHeight: .infinity)
      if splits, model.showsPanel {
        Divider()
        TemplateSetup(model: model, shown: shown).frame(width: ShadowMetrics.inspector)
      }
    }
  }

  private var modes: some View {
    Picker(selection: Binding(get: { mode }, set: { model.mode = $0 })) {
      Text("Content", tableName: "Templates").tag(TemplateModel.Mode.content).accessibilityIdentifier(TemplatesAccessibilityID.editorContent)
      if !splits { Text("Setup", tableName: "Templates").tag(TemplateModel.Mode.setup).accessibilityIdentifier(TemplatesAccessibilityID.editorSetup) }
      Text("Preview", tableName: "Templates").tag(TemplateModel.Mode.preview).accessibilityIdentifier(TemplatesAccessibilityID.editorPreview)
    } label: {
      Text("Show", tableName: "Templates")
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .accessibilityIdentifier(TemplatesAccessibilityID.editorMode)
  }

  @ViewBuilder
  private func main(_ shown: TemplateModel.Shown) -> some View {
    switch mode {
    case .content: PageScreen(page: shown.template.root)
    case .setup: TemplateSetup(model: model, shown: shown)
    case .preview: TemplateTryout(model: model, shown: shown)
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    if let shown {
      #if os(macOS)
        // Anywhere above the page itself, macOS 27 loses the picker's place once the pointer moves over the page.
        ToolbarItem(placement: .principal) { modes }
      #endif
      if let variant = shown.template.variant.known, variant != .block {
        ToolbarItem(placement: .primaryAction) {
          Button {
            isUsing = true
          } label: {
            Label(title: { Text("Use Template…", tableName: "Templates") }, icon: { Image(systemName: "plus.square.on.square") })
          }
          .shadowBarItem()
          .help(Text("Make a page from this template", tableName: "Templates"))
          .accessibilityIdentifier(TemplatesAccessibilityID.editorUse)
        }
      }
      if splits {
        ToolbarItem(placement: .primaryAction) {
          Button {
            model.showsPanel.toggle()
          } label: {
            Label {
              model.showsPanel ? Text("Hide Setup", tableName: "Templates") : Text("Show Setup", tableName: "Templates")
            } icon: {
              Image(systemName: "sidebar.trailing")
            }
          }
          .shadowBarItem()
          .accessibilityIdentifier(TemplatesAccessibilityID.editorPanel)
        }
      }
      ToolbarItem(placement: .primaryAction) { more(shown) }
    }
  }

  private func more(_ shown: TemplateModel.Shown) -> some View {
    Menu {
      Group {
        if shown.template.variant.known != nil {
          Button {
            model.duplicate(shown.template)
          } label: {
            Label(title: { Text("Duplicate Template", tableName: "Templates") }, icon: { Image(systemName: "plus.square.on.square") })
          }
          .accessibilityIdentifier(TemplatesAccessibilityID.editorDuplicate)
        }
        Button(role: .destructive) {
          delete(shown.template)
        } label: {
          Label(title: { Text("Delete Template", tableName: "Templates") }, icon: { Image(systemName: "trash") })
        }
        .accessibilityIdentifier(TemplatesAccessibilityID.editorDelete)
      }
      .shadowMenuContent()
    } label: {
      Label(title: { Text("More", tableName: "Templates") }, icon: { Image(systemName: "ellipsis") })
    }
    .menuIndicator(.hidden)
    .shadowBarItem()
    .accessibilityIdentifier(TemplatesAccessibilityID.editorMore)
  }

  /// Every other kind can be deleted without asking, since nothing depends on it and Undo brings it back.
  private func delete(_ template: TemplateRecord) {
    guard template.variant == .block else { return model.delete(template) }
    Task {
      await model.loadUses()
      if model.uses.isEmpty { model.delete(template) } else { deleting = template }
    }
  }

  private func failed(_ error: PresentedError) -> some View {
    ShadowContentUnavailable(
      Text(verbatim: error.headline), kind: .error, message: error.detail.map { Text(verbatim: $0) }, identifier: TemplatesAccessibilityID.editorFailed
    ) {
      Button {
        model.attempt += 1
      } label: {
        Text("Try Again", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.editorTryAgain)
    }
    .fillingSurface()
  }

  private func waiting(_ name: String) -> some View {
    ShadowContentUnavailable(
      Text("“\(TemplateWords.name(name))” is still arriving", tableName: "Templates"), systemImage: "icloud.and.arrow.down",
      message: Text("Its content shows here as soon as this device has it.", tableName: "Templates"), identifier: TemplatesAccessibilityID.editorWaiting
    )
    .fillingSurface()
  }

  private func gone(_ canRestore: Bool) -> some View {
    ShadowContentUnavailable(
      Text("This template was deleted", tableName: "Templates"), systemImage: "trash",
      message: canRestore ? Text("You can still bring it back.", tableName: "Templates") : Text("Pages made from it are still in your workspace.", tableName: "Templates"),
      identifier: TemplatesAccessibilityID.editorGone
    ) {
      if canRestore {
        Button {
          model.restore()
        } label: {
          Text("Restore Template", tableName: "Templates")
        }
        .accessibilityIdentifier(TemplatesAccessibilityID.editorRestore)
      }
      Button {
        model.window.navigator.open(.templates)
      } label: {
        Text("Show All Templates", tableName: "Templates")
      }
      .accessibilityIdentifier(TemplatesAccessibilityID.editorAllTemplates)
    }
    .fillingSurface()
  }
}

/// What the template makes, with sample answers that can be changed to see each section come and go.
private struct TemplateTryout: View {
  @Bindable var model: TemplateModel
  let shown: TemplateModel.Shown
  @FocusState private var focus: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.space5) {
        if !shown.template.form.isEmpty {
          VStack(alignment: .leading, spacing: Spacing.space4) {
            VStack(alignment: .leading, spacing: Spacing.space1) {
              Text("Sample answers", tableName: "Templates").shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
              Text("Change them to see what the page becomes. Nothing is saved.", tableName: "Templates").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
            }
            AnswerFields(form: shown.template.form, draft: $model.samples, context: model.context, focus: $focus)
          }
        }
        TemplatePreview(content: shown.content, answers: model.samples.given, context: model.context)
      }
      .padding(Spacing.space5)
      .frame(maxWidth: ShadowMetrics.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
  }
}
