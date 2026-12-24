import FolioCore
import ShadowDesignSystem
import SwiftUI

/// The dialogs of a text block: beside the words where there is room, as a sheet where there is not.
struct TextDialogs: ViewModifier {
  @Bindable var controller: BlockTextController
  @Environment(\.openURL) private var openURL
  #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
  #endif

  func body(content: Content) -> some View {
    content
      .popover(item: editor, attachmentAnchor: .rect(.rect(anchor)), arrowEdge: .bottom) { dialog in
        Group {
          switch dialog {
          case .link(let draft): LinkEditor(draft: draft, controller: controller, isSheet: isSheet)
          case .date(let draft): DateMentionEditor(draft: draft, controller: controller, isSheet: isSheet)
          case .open: EmptyView()
          }
        }
        .shadowTheme()
        .onDisappear { controller.dialogClosed() }
      }
      .confirmationDialog(Text("Open this link?", tableName: "TextBlock"), isPresented: isOpening, titleVisibility: .visible, presenting: controller.dialog?.url) { url in
        Button {
          openURL(url)
        } label: {
          Text("Open Link", tableName: "TextBlock")
        }
        .accessibilityIdentifier(TextBlockAccessibilityID.openLinkConfirm)
        Button(role: .cancel) {
        } label: {
          Text("Cancel", tableName: "TextBlock")
        }
        .accessibilityIdentifier(TextBlockAccessibilityID.openLinkCancel)
      } message: { url in
        Text(verbatim: url.absoluteString)
      }
  }

  private var editor: Binding<TextDialog?> {
    Binding {
      if controller.dialog?.url == nil { controller.dialog } else { nil }
    } set: { new in
      if new == nil, controller.dialog?.url == nil { controller.dialog = nil }
    }
  }

  private var isOpening: Binding<Bool> { Binding(get: { controller.dialog?.url != nil }, set: { if !$0, controller.dialog?.url != nil { controller.dialog = nil } }) }

  private var anchor: CGRect { controller.dialog.flatMap { controller.anchor(of: $0) } ?? .zero }

  /// Read here because the inside of a popover calls itself narrow.
  private var isSheet: Bool {
    #if os(iOS)
      sizeClass == .compact
    #else
      false
    #endif
  }
}

/// The frame both editors share. A popover has its buttons below; a sheet has them in its bar.
struct TextDialogFrame<Content: View>: View {
  let title: Text
  let cancelID: String
  let doneID: String
  let isSheet: Bool
  var isDoneDisabled = false
  let cancel: () -> Void
  let done: () -> Void
  @ViewBuilder let content: Content

  var body: some View {
    if isSheet {
      content
        .shadowSheetHeader(
          title, cancel: ShadowSheetCancel(Text("Cancel", tableName: "TextBlock"), identifier: cancelID, action: cancel),
          confirm: ShadowSheetConfirm(Text("Done", tableName: "TextBlock"), isDisabled: isDoneDisabled, identifier: doneID, action: done)
        )
        .shadowSheetStyle(.partial)
    } else {
      VStack(alignment: .leading, spacing: Spacing.space3) {
        title.shadowFont(.headline).foregroundStyle(ShadowColor.textPrimary).accessibilityAddTraits(.isHeader)
        content
        HStack(spacing: Spacing.space2) {
          Spacer()
          Button(role: .cancel, action: cancel) { Text("Cancel", tableName: "TextBlock") }
            .buttonStyle(.shadowBordered)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier(cancelID)
          Button(action: done) { Text("Done", tableName: "TextBlock") }
            .buttonStyle(.shadowFilled)
            .keyboardShortcut(.defaultAction)
            .disabled(isDoneDisabled)
            .accessibilityIdentifier(doneID)
        }
      }
      .padding(Spacing.space4)
      .frame(width: Self.width)
    }
  }

  private static var width: CGFloat { 340 }
}

/// Changes the date of a mention, or makes one.
struct DateMentionEditor: View {
  let draft: DateDraft
  let controller: BlockTextController
  let isSheet: Bool
  @State private var value: DateValue?

  init(draft: DateDraft, controller: BlockTextController, isSheet: Bool) {
    self.draft = draft
    self.controller = controller
    self.isSheet = isSheet
    _value = State(initialValue: draft.value)
  }

  var body: some View {
    TextDialogFrame(
      title: Text("Date", tableName: "TextBlock"), cancelID: TextBlockAccessibilityID.dateEditorCancel, doneID: TextBlockAccessibilityID.dateEditorDone,
      isSheet: isSheet, cancel: close, done: save
    ) {
      DateValueEditor(value: $value, today: controller.today)
    }
  }

  private func close() { controller.dialog = nil }

  private func save() {
    close()
    controller.apply(draft, value)
  }
}
