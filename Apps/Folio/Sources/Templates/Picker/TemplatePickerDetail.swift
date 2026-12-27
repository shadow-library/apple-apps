import FolioCore
import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

/// What the chosen template asks, where its page goes, and how it will look.
struct TemplatePickerDetail: View {
  let model: TemplatePickerModel
  let showsBack: Bool
  var focus: FocusState<String?>.Binding
  @State private var isChoosingPlace = false

  static let titleFocus = "title field"

  var body: some View {
    @Bindable var model = model
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: Spacing.space5) {
          if showsBack { back }
          heading
          if let failure = model.failure { failed(failure) }
          if model.startsRepeating { RepeatsByItselfNote(identifier: TemplatesAccessibilityID.pickerRepeats) }
          if model.canSync { copyOrSynced($model.isSynced) }
          if let content = model.content {
            if !model.isSynced, !model.startsRepeating { questions($model.title, $model.draft) }
            if model.makesPage, !model.startsRepeating { place }
            preview(of: content)
          } else if model.failure == nil {
            ShadowLoading(Text("Loading the template", tableName: "Templates"), extent: .section)
          }
        }
        .modifier(PickerInsets(isLeading: false))
        .frame(maxWidth: ShadowMetrics.readableWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
      }
      .scrollDismissesKeyboard(.interactively)
      .disabled(model.isWorking)
      .onChange(of: model.refusals) {
        guard let key = model.problems.first?.key else { return }
        focus.wrappedValue = key
        proxy.scrollTo(key, anchor: .center)
      }
    }
    .sheet(isPresented: $isChoosingPlace) { PlaceSheet(place: model.place) { model.place = $0 } }
  }

  private var back: some View {
    Button {
      model.choose(nil)
    } label: {
      Label {
        Text("All Templates", tableName: "Templates")
      } icon: {
        Image(systemName: "chevron.backward")
      }
      .frame(minHeight: ShadowDensity.current == .touch ? ShadowMetrics.tapTarget : ShadowMetrics.rowMac)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(ShadowColor.accentText)
    .accessibilityIdentifier(TemplatesAccessibilityID.pickerBack)
  }

  @ViewBuilder
  private var heading: some View {
    if let entry = model.entry {
      HStack(alignment: .top, spacing: Spacing.space3) {
        PageIconView(icon: entry.icon, variant: entry.variant.pageVariant, side: Spacing.space8)
        VStack(alignment: .leading, spacing: Spacing.space1) {
          Text(verbatim: TemplateWords.name(entry.name)).shadowFont(.title3).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
          if !entry.summary.isEmpty { Text(verbatim: entry.summary).shadowFont(.subheadline).foregroundStyle(ShadowColor.textSecondary) }
        }
      }
    }
  }

  private func failed(_ error: PresentedError) -> some View {
    ShadowCallout(
      Text(verbatim: error.headline), message: error.detail.map { Text(verbatim: $0) }, intent: .danger, identifier: TemplatesAccessibilityID.pickerFailure
    ) {
      if model.content == nil {
        Button {
          model.tryAgain()
        } label: {
          Text("Try Again", tableName: "Templates")
        }
        .accessibilityIdentifier(TemplatesAccessibilityID.pickerTryAgain)
      }
    }
  }

  private func copyOrSynced(_ isSynced: Binding<Bool>) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Picker(selection: isSynced) {
        Text("A copy", tableName: "Templates").tag(false).accessibilityIdentifier(TemplatesAccessibilityID.pickerCopy)
        Text("The block itself", tableName: "Templates").tag(true).accessibilityIdentifier(TemplatesAccessibilityID.pickerSynced)
      } label: {
        Text("Insert as", tableName: "Templates")
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .accessibilityIdentifier(TemplatesAccessibilityID.pickerInsertAs)
      Group {
        if model.isSynced {
          Text("A change to the reusable block shows everywhere it is used.", tableName: "Templates")
        } else {
          Text("Blocks of this page’s own. Later changes to the reusable block don’t reach them.", tableName: "Templates")
        }
      }
      .shadowFont(.footnote)
      .foregroundStyle(ShadowColor.textSecondary)
    }
  }

  @ViewBuilder
  private func questions(_ title: Binding<String>, _ draft: Binding<AnswerDraft>) -> some View {
    if model.offersTitle || !model.form.isEmpty {
      VStack(alignment: .leading, spacing: Spacing.space4) {
        if model.offersTitle {
          VStack(alignment: .leading, spacing: Spacing.space1) {
            Text("Title", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).accessibilityHidden(true)
            TextField(text: title, prompt: Text(verbatim: TemplateWords.pageTitle(model.suggestedTitle)).shadowPrompt()) { Text("Title", tableName: "Templates") }
              .labelsHidden()
              .focused(focus, equals: Self.titleFocus)
              .shadowField(isFocused: focus.wrappedValue == Self.titleFocus, identifier: TemplatesAccessibilityID.pickerTitle)
          }
        }
        AnswerFields(form: model.form, draft: draft, context: model.context, focus: focus)
      }
    }
  }

  private var place: some View {
    let name = model.destination.name ?? String(localized: "Top of the workspace", table: "Templates")
    return HStack(spacing: Spacing.space3) {
      VStack(alignment: .leading, spacing: Spacing.space05) {
        Text("Where it goes", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary)
        Text(verbatim: name).shadowFont(.body).foregroundStyle(ShadowColor.textSecondary)
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      if model.canChoosePlace {
        Button {
          isChoosingPlace = true
        } label: {
          Text("Change…", tableName: "Templates")
        }
        .buttonStyle(.shadowBordered)
        .accessibilityLabel(Text("Change where it goes", tableName: "Templates"))
        .accessibilityIdentifier(TemplatesAccessibilityID.pickerPlace)
      }
    }
  }

  private func preview(of content: TemplateContent) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      Text("Preview", tableName: "Templates").shadowFont(.subheadline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
      TemplatePreview(content: content, answers: previewAnswers, context: model.previewContext) { title in
        if model.title.isEmpty { model.suggestedTitle = title }
      }
      .id(model.chosen)
    }
  }

  private var previewAnswers: FormAnswers { model.isSynced ? FormAnswers() : model.answers }
}

/// The space around the picker's two halves. A Mac sheet has its own margin already.
struct PickerInsets: ViewModifier {
  let isLeading: Bool

  func body(content: Content) -> some View {
    #if os(macOS)
      content.padding(isLeading ? .trailing : .leading, Spacing.space4).padding(isLeading ? .leading : .trailing, Spacing.space1)
    #else
      content.padding(isLeading ? Spacing.space4 : Spacing.space5)
    #endif
  }
}

/// Where a page goes, chosen from the workspace's tree.
struct PlaceSheet: View {
  @State private var place: PageContainer
  private let title: Text
  private let excluding: Set<PageID>
  private let onChoose: (PageContainer) -> Void
  @Environment(\.dismiss) private var dismiss

  init(place: PageContainer, title: Text = Text("Choose a Place", tableName: "Templates"), excluding: Set<PageID> = [], onChoose: @escaping (PageContainer) -> Void) {
    _place = State(initialValue: place)
    self.title = title
    self.excluding = excluding
    self.onChoose = onChoose
  }

  var body: some View {
    PagePicker(selection: $place, excluding: excluding, onReturn: choose)
      #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
      #endif
      .shadowSheetHeader(
        title, contentInsets: .none,
        cancel: ShadowSheetCancel(Text("Cancel", tableName: "Templates"), identifier: TemplatesAccessibilityID.placeCancel) { dismiss() },
        confirm: ShadowSheetConfirm(Text("Choose", tableName: "Templates"), identifier: TemplatesAccessibilityID.placeChoose, action: choose)
      )
      .shadowSheetStyle(.form)
  }

  private func choose() {
    onChoose(place)
    dismiss()
  }
}
