import ShadowAppShell
import ShadowDesignSystem
import SwiftUI

struct ChapterEditorView: View {
  @Bindable var editor: ChapterEditorModel
  let onLeave: () -> Void
  @State private var replaced: ChapterText?
  @State private var confirmingLeave = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space4) {
      banner
      TextField(text: $editor.draftTitle, prompt: Text("Untitled chapter", tableName: "Reader")) { Text("Chapter title", tableName: "Reader") }
        .shadowField(identifier: ChapterAccessibilityID.editorTitle)
        .disabled(!editor.isEditable)
      ShadowTextEditor(text: $editor.draftBody, placeholder: Text("Write the chapter here.", tableName: "Reader"), minHeight: 360) { _ in Text(verbatim: "") }
        .disabled(!editor.isEditable)
        .accessibilityIdentifier(ChapterAccessibilityID.editorBody)
      footer
    }
    .onChange(of: editor.text) { editor.textChanged() }
    .confirmationDialog(Text("Leave the editor?", tableName: "Reader"), isPresented: $confirmingLeave, titleVisibility: .visible) {
      Button(role: .destructive) {
        onLeave()
      } label: {
        Text("Leave", tableName: "Reader")
      }
      .accessibilityIdentifier(ChapterAccessibilityID.editorLeaveConfirm)
      Button(role: .cancel) {
      } label: {
        Text("Stay", tableName: "Reader")
      }
      .accessibilityIdentifier(ChapterAccessibilityID.editorLeaveStay)
    } message: {
      Text(verbatim: editor.status.leaveWarning)
    }
  }

  @ViewBuilder
  private var banner: some View {
    switch editor.status {
    case .conflict:
      ShadowCallout(
        Text("A newer version of this chapter arrived", tableName: "Reader"),
        message: Text("Your edits are waiting. Saving would replace a version you have not read.", tableName: "Reader"), intent: .warning
      ) {
        HStack {
          Button {
            editor.keepMine()
          } label: {
            Text("Keep My Text", tableName: "Reader")
          }
          .accessibilityIdentifier(ChapterAccessibilityID.editorKeepMine)
          .disabled(editor.theirs == nil)
          Button {
            replaced = editor.takeTheirs()
          } label: {
            Text("Use the Newer Version", tableName: "Reader")
          }
          .accessibilityIdentifier(ChapterAccessibilityID.editorUseNewer)
          .disabled(editor.theirs == nil)
          copyButton
          leaveButton
        }
      }
    case .locked:
      ShadowCallout(
        Text("This chapter was finalized", tableName: "Reader"), message: Text("Your edits cannot be saved here. Copy them before you leave.", tableName: "Reader"),
        intent: .warning
      ) {
        HStack {
          copyButton
          leaveButton
        }
      }
    case .deleted:
      ShadowCallout(
        Text("This chapter's draft was removed", tableName: "Reader"), message: Text("Your edits cannot be saved here. Copy them before you leave.", tableName: "Reader"),
        intent: .warning
      ) {
        HStack {
          copyButton
          leaveButton
        }
      }
    case .failed(let error):
      ShadowCallout(Text("Your changes were not saved", tableName: "Reader"), message: error.text, intent: .danger) {
        Button {
          editor.retry()
          Task { await editor.save() }
        } label: {
          Text("Try Again", tableName: "Reader")
        }
        .accessibilityIdentifier(ChapterAccessibilityID.editorRetry)
      }
    case .idle, .saving:
      if let replacedText = replaced {
        ShadowCallout(Text("Your edits were replaced with the newer version", tableName: "Reader"), intent: .info) {
          Button {
            editor.restore(replacedText)
            replaced = nil
          } label: {
            Text("Undo", tableName: "Reader")
          }
          .accessibilityIdentifier(ChapterAccessibilityID.editorUndo)
        }
      }
    }
  }

  private var leaveButton: some View {
    Button {
      confirmingLeave = true
    } label: {
      Text("Leave Editor", tableName: "Reader")
    }
    .accessibilityIdentifier(ChapterAccessibilityID.editorLeave)
  }

  private var copyButton: some View {
    Button {
      Clipboard.copy(editor.text.title.isEmpty ? editor.text.body : "\(editor.text.title)\n\n\(editor.text.body)")
    } label: {
      Text("Copy My Text", tableName: "Reader")
    }
    .accessibilityIdentifier(ChapterAccessibilityID.editorCopy)
  }

  private var footer: some View {
    let words = editor.words
    return HStack(spacing: Spacing.space3) {
      saveState
      Spacer()
      Text("\(words) words", tableName: "Reader")
    }
    .shadowFont(.footnote)
    .foregroundStyle(ShadowColor.textSecondary)
    .monospacedDigit()
  }

  @ViewBuilder
  private var saveState: some View {
    switch editor.status {
    case .saving: Text("Saving…", tableName: "Reader").accessibilityIdentifier(ChapterAccessibilityID.editorSaving)
    case .idle where editor.isDirty: Text("Unsaved changes", tableName: "Reader").accessibilityIdentifier(ChapterAccessibilityID.editorUnsaved)
    case .idle: Text("Saved", tableName: "Reader").accessibilityIdentifier(ChapterAccessibilityID.editorSaved)
    case .conflict, .failed, .locked, .deleted: Text("Not saved", tableName: "Reader").accessibilityIdentifier(ChapterAccessibilityID.editorNotSaved)
    }
  }
}

extension ChapterEditorModel {
  var draftTitle: String {
    get { text.title }
    set { text.title = newValue }
  }

  var draftBody: String {
    get { text.body }
    set { text.body = newValue }
  }
}

enum WordCount {
  static func words(in text: String) -> Int {
    text.split(whereSeparator: \.isWhitespace).count
  }
}
