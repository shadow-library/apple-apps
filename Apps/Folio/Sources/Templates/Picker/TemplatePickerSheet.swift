import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// Starts a page, or fills in part of one, from a template: the list on one side and what the chosen one asks and makes on the other, or one after the other where
/// there is no room for both.
struct TemplatePickerSheet: View {
  let target: TemplateTarget
  /// Opens with this template chosen, as from its own screen.
  var chosen: TemplateChoice?
  @Environment(FolioServices.self) private var services
  @Environment(FolioWindowModel.self) private var window

  var body: some View {
    TemplatePicker(model: TemplatePickerModel(target: target, chosen: chosen, services: services, window: window))
  }
}

private struct TemplatePicker: View {
  @State private var model: TemplatePickerModel
  @State private var dismissGuard = ShadowDismissGuard()
  @State private var width: CGFloat = 0
  @FocusState private var focus: String?
  @Environment(\.dismiss) private var dismiss

  private static let twoColumns: CGFloat = 620
  private static let listWidth: CGFloat = 264

  init(model: TemplatePickerModel) {
    _model = State(initialValue: model)
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
      .shadowSheetHeader(title, contentInsets: .none, cancel: cancel, confirm: confirm)
      .shadowDismissGuard(
        $dismissGuard, title: Text("Discard your answers?", tableName: "Templates"), discardTitle: Text("Discard", tableName: "Templates"),
        keepEditingTitle: Text("Keep Editing", tableName: "Templates"), discardIdentifier: TemplatesAccessibilityID.pickerDiscard,
        keepEditingIdentifier: TemplatesAccessibilityID.pickerKeepEditing
      ) {
        dismiss()
      }
      .templateSheet()
      .task(id: model.attempt) { await model.observe() }
      .task(id: model.loading) { await model.load() }
      .onChange(of: hasAnswers) { _, hasAnswers in dismissGuard.hasUnsavedChanges = hasAnswers }
      .onChange(of: model.isWorking) { _, isWorking in dismissGuard.isBusy = isWorking }
  }

  private var hasAnswers: Bool { !model.draft.given.keys.isEmpty || !model.title.isEmpty }
  private var isWide: Bool { width >= Self.twoColumns }

  @ViewBuilder
  private var content: some View {
    if isWide {
      HStack(spacing: 0) {
        TemplatePickerList(model: model, choosesWithArrows: true, focus: $focus).frame(width: Self.listWidth)
        Divider()
        detail
      }
    } else if model.chosen == nil {
      TemplatePickerList(model: model, choosesWithArrows: false, focus: $focus)
    } else {
      detail
    }
  }

  @ViewBuilder
  private var detail: some View {
    if model.chosen == nil {
      ShadowContentUnavailable(
        Text("Choose a template", tableName: "Templates"), systemImage: "square.on.square.dashed",
        message: Text("Its questions and a preview show here.", tableName: "Templates"), identifier: TemplatesAccessibilityID.pickerNothingChosen
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      TemplatePickerDetail(model: model, showsBack: !isWide, focus: $focus)
    }
  }

  private var title: Text {
    model.makesPage ? Text("New from Template", tableName: "Templates") : Text("Insert Template", tableName: "Templates")
  }

  private var cancel: ShadowSheetCancel {
    ShadowSheetCancel(Text("Cancel", tableName: "Templates"), isDisabled: model.isWorking, identifier: TemplatesAccessibilityID.pickerCancel) {
      if dismissGuard.requestDismiss() { dismiss() }
    }
  }

  private var confirm: ShadowSheetConfirm {
    let title =
      if !model.makesPage {
        Text("Insert", tableName: "Templates")
      } else if model.startsRepeating {
        Text("Start", tableName: "Templates")
      } else {
        Text("Create", tableName: "Templates")
      }
    return ShadowSheetConfirm(
      title, isDisabled: model.content == nil || model.isWorking, submitShortcut: true, identifier: TemplatesAccessibilityID.pickerCreate, action: create)
  }

  private func create() {
    Task {
      if await model.create() {
        dismiss()
      } else if model.draft.showsMissing, let first = model.problems.first {
        focus = first.key
      }
    }
  }
}

extension View {
  /// Large enough for a list beside a page, and as large as the window allows on an iPad.
  func templateSheet() -> some View {
    #if os(macOS)
      frame(minWidth: 680, idealWidth: 860, minHeight: 440, idealHeight: 640)
        .presentationSizing(.fitted)
        .presentationBackground(ShadowColor.surfaceRaised)
    #else
      presentationSizing(.page)
        .presentationDragIndicator(.visible)
        .presentationBackground(ShadowColor.surfaceRaised)
    #endif
  }
}
