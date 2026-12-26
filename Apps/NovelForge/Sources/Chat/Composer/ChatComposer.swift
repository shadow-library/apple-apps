import NovelForgeCore
import ShadowDesignSystem
import SwiftUI

struct ChatComposer: View {
  @Bindable var state: ChatComposerState
  @Binding var draft: String
  let sessionMode: ChatSessionMode
  let offer: ChatReplyOffer
  let isOpening: Bool
  let canSend: Bool
  let isSending: Bool
  let isLocked: Bool
  let isRunning: Bool
  /// Nil for the opening composer, whose chat is created with the mode.
  let saveMode: ((ChatSessionMode) async -> Bool)?
  let send: () -> Void
  var stop: (() -> Void)?
  @FocusState private var isFocused: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space2) {
      if !state.chips.isEmpty { ChatComposerPassages(state: state) }
      TextField(text: $draft, prompt: placeholder.shadowPrompt(), axis: .vertical) {
        Text("Message", tableName: "ChatComposer")
      }
      .lineLimit(typeSize.isAccessibilitySize ? 1...3 : 1...6)
      .shadowField(identifier: ChatAccessibilityID.composerMessage)
      .disabled(isLocked || isSending)
      .focused($isFocused)
      .onSubmit(submit)
      .onChange(of: state.focusRequest) { isFocused = true }
      controls
      if state.proseEdits {
        Text("Forge may rewrite the chapter text itself.", tableName: "ChatComposer").shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
      if let caption {
        caption.shadowFont(.footnote).foregroundStyle(ShadowColor.textSecondary)
      }
    }
    .padding(Spacing.space3)
    .background(ShadowColor.surfaceApp)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(ChatAccessibilityID.composerPanel)
  }

  @ViewBuilder
  private var controls: some View {
    if typeSize.isAccessibilitySize {
      HStack(spacing: Spacing.space3) {
        ChatComposerOptionsMenu(
          mode: Binding(get: { state.mode(in: sessionMode) }, set: { mode in Task { await state.choose(mode, current: sessionMode, save: saveMode) } }),
          canChangeMode: state.canChangeMode(isLocked: isLocked, isRunning: isRunning, isSending: isSending), options: $state.replyOptions, offer: offer,
          proseEdits: $state.proseEdits
        )
        .disabled(isLocked)
        Spacer(minLength: Spacing.space2)
        action
      }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: Spacing.space3) {
          modeMenu
          replyOptions
          proseEdits(fitting: true)
          Spacer(minLength: Spacing.space2)
          action
        }
        VStack(alignment: .leading, spacing: Spacing.space2) {
          HStack(spacing: Spacing.space3) {
            modeMenu
            replyOptions
            Spacer(minLength: Spacing.space2)
            action
          }
          proseEdits(fitting: true)
        }
        VStack(alignment: .leading, spacing: Spacing.space2) {
          modeMenu
          replyOptions
          proseEdits(fitting: false)
          action.frame(maxWidth: .infinity, alignment: .trailing)
        }
      }
    }
  }

  private var modeMenu: some View {
    ChatComposerModeMenu(value: state.mode(in: sessionMode)) { mode in
      Task { await state.choose(mode, current: sessionMode, save: saveMode) }
    }
    .disabled(!state.canChangeMode(isLocked: isLocked, isRunning: isRunning, isSending: isSending))
  }

  private var replyOptions: some View {
    ChatReplyOptionsMenu(options: $state.replyOptions, offer: offer)
      .disabled(isLocked)
  }

  @ViewBuilder
  private func proseEdits(fitting: Bool) -> some View {
    let toggle = Toggle(isOn: $state.proseEdits) {
      Text("Edit prose", tableName: "ChatComposer")
    }
    .toggleStyle(.switch)
    .controlSize(.small)
    .disabled(isLocked)
    .accessibilityIdentifier(ChatAccessibilityID.composerProseEdits)
    if fitting { toggle.lineLimit(1).fixedSize(horizontal: true, vertical: false) } else { toggle }
  }

  @ViewBuilder
  private var action: some View {
    if isRunning, let stop {
      Button(action: stop) {
        Label {
          Text("Stop", tableName: "ChatComposer")
        } icon: {
          Image(systemName: "stop.fill")
        }
      }
      .labelStyle(.iconOnly)
      .keyboardShortcut(".", modifiers: .command)
      .accessibilityIdentifier(ChatAccessibilityID.composerStop)
    } else {
      Button(action: submit) {
        Label {
          Text("Send", tableName: "ChatComposer")
        } icon: {
          Image(systemName: "arrow.up")
        }
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.shadowProminent)
      .keyboardShortcut(.return, modifiers: .command)
      .disabled(!canSend)
      .accessibilityIdentifier(ChatAccessibilityID.composerSend)
    }
  }

  private var placeholder: Text {
    if !state.chips.isEmpty { return Text("Add a note for the whole revision…", tableName: "ChatComposer") }
    if state.justDiscussing { return Text("Think out loud — what if…", tableName: "ChatComposer") }
    return Text("Tell the chat what you want, or ask it anything…", tableName: "ChatComposer")
  }

  private var caption: Text? {
    let typed = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    if typed && state.switching != nil { return Text("Saving the mode. Send again in a moment.", tableName: "ChatComposer") }
    if state.hasStaleChips { return Text("A passage you commented on changed — select it again, or remove its comment.", tableName: "ChatComposer") }
    if isOpening && !state.chips.isEmpty && !typed { return Text("Write a message to start the chat — your comments go with it.", tableName: "ChatComposer") }
    return nil
  }

  private func submit() {
    guard canSend else { return }
    send()
  }
}

struct ChatComposerModeMenu: View {
  let value: ChatComposerMode
  let change: @MainActor (ChatComposerMode) -> Void

  var body: some View {
    Menu {
      Picker(selection: Binding(get: { value }, set: change)) {
        ForEach(ChatComposerMode.allCases, id: \.self) { mode in
          VStack(alignment: .leading) {
            mode.label
            mode.detail
          }
          .tag(mode)
        }
      } label: {
        Text("Mode", tableName: "ChatComposer")
      }
      .pickerStyle(.inline)
    } label: {
      value.label
    }
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .accessibilityIdentifier(ChatAccessibilityID.composerMode)
    .accessibilityLabel(Text("Mode", tableName: "ChatComposer"))
    .accessibilityValue(value.label)
  }
}

extension ChatComposerMode {
  var label: Text {
    switch self {
    case .editFreely: Text("Edit freely", tableName: "ChatComposer")
    case .askFirst: Text("Ask first", tableName: "ChatComposer")
    case .justDiscuss: Text("Just discuss", tableName: "ChatComposer")
    }
  }

  var detail: Text {
    switch self {
    case .editFreely: Text("Applies most Story Bible changes right away. Removals, plans, prose and secrets still ask. Undo any time.", tableName: "ChatComposer")
    case .askFirst: Text("Suggests every change. You approve each one.", tableName: "ChatComposer")
    case .justDiscuss: Text("Nothing changes until you approve it.", tableName: "ChatComposer")
    }
  }
}

struct ChatReplyOptionsMenu: View {
  @Binding var options: ChatReplyOptions
  let offer: ChatReplyOffer
  @Environment(AdultConfirmationModel.self) private var adult
  @State private var confirmingAge = false

  var body: some View {
    if !offer.isEmpty {
      Menu {
        ChatReplyOptionToggles(options: $options, offer: offer) { confirmingAge = true }
      } label: {
        label
      }
      .menuStyle(.button)
      .buttonStyle(.borderless)
      .accessibilityIdentifier(ChatAccessibilityID.composerReplyOptions)
      .accessibilityLabel(Text("Reply options", tableName: "ChatComposer"))
      .accessibilityValue(isOn ? label : Text("none", tableName: "ChatComposer"))
      .sheet(isPresented: $confirmingAge) {
        AdultConfirmationSheet(adult: adult) { options.unrestricted = true }
      }
    }
  }

  private var isOn: Bool { (options.thinkDeeper && offer.thinkDeeper) || (options.unrestricted && offer.unrestricted == .open) }

  private var label: Text {
    switch (options.thinkDeeper && offer.thinkDeeper, options.unrestricted && offer.unrestricted == .open) {
    case (true, true): Text("Think deeper · Unrestricted", tableName: "ChatComposer")
    case (true, false): Text("Think deeper", tableName: "ChatComposer")
    case (false, true): Text("Unrestricted", tableName: "ChatComposer")
    case (false, false): Text("Reply options", tableName: "ChatComposer")
    }
  }
}

private struct ChatReplyOptionToggles: View {
  @Binding var options: ChatReplyOptions
  let offer: ChatReplyOffer
  let confirmAge: () -> Void

  var body: some View {
    if offer.thinkDeeper {
      Toggle(isOn: $options.thinkDeeper) {
        Text("Think deeper", tableName: "ChatComposer")
        Text("Takes longer and uses more of your allowance.", tableName: "ChatComposer")
      }
    }
    if offer.unrestricted != .hidden {
      Toggle(isOn: unrestricted) {
        Text("Unrestricted", tableName: "ChatComposer")
        Text("For dark or explicit material in this reply.", tableName: "ChatComposer")
      }
      .accessibilityHint(offer.unrestricted == .gated ? Text("Asks you to confirm your age first.", tableName: "ChatComposer") : Text(verbatim: ""))
    }
  }

  private var unrestricted: Binding<Bool> {
    Binding {
      options.unrestricted && offer.unrestricted == .open
    } set: { on in
      guard on, offer.unrestricted == .gated else {
        options.unrestricted = on
        return
      }
      confirmAge()
    }
  }
}

struct ChatComposerOptionsMenu: View {
  @Binding var mode: ChatComposerMode
  let canChangeMode: Bool
  @Binding var options: ChatReplyOptions
  let offer: ChatReplyOffer
  @Binding var proseEdits: Bool
  @Environment(AdultConfirmationModel.self) private var adult
  @State private var confirmingAge = false

  var body: some View {
    Menu {
      Picker(selection: $mode) {
        ForEach(ChatComposerMode.allCases, id: \.self) { mode in mode.label.tag(mode) }
      } label: {
        Text("Mode", tableName: "ChatComposer")
      }
      .pickerStyle(.inline)
      .disabled(!canChangeMode)
      ChatReplyOptionToggles(options: $options, offer: offer) { confirmingAge = true }
      Toggle(isOn: $proseEdits) { Text("Edit prose", tableName: "ChatComposer") }
        .accessibilityIdentifier(ChatAccessibilityID.composerProseEdits)
    } label: {
      Label(title: { Text("Chat Options", tableName: "ChatComposer") }, icon: { Image(systemName: "slider.horizontal.3") })
        .labelStyle(.iconOnly)
        .frame(minWidth: ShadowMetrics.tapTarget, minHeight: ShadowMetrics.tapTarget)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .accessibilityIdentifier(ChatAccessibilityID.composerOptions)
    .accessibilityValue(mode.label)
    .sheet(isPresented: $confirmingAge) {
      AdultConfirmationSheet(adult: adult) { options.unrestricted = true }
    }
  }
}

struct ChatComposerPassages: View {
  let state: ChatComposerState
  @Environment(NovelNavigator.self) private var navigator

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.space1) {
      ForEach(state.chips) { chip in
        HStack(alignment: .top, spacing: Spacing.space2) {
          Button {
            navigator.open(.reader, ReaderRoute.chapter(chip.passage.chapter))
          } label: {
            passage(chip)
          }
          .buttonStyle(.plain)
          .help(Text(verbatim: chip.passage.quote))
          Button {
            state.remove(chip.id)
          } label: {
            Label {
              Text("Remove the comment on chapter \(chip.passage.chapter)", tableName: "ChatComposer")
            } icon: {
              Image(systemName: "xmark")
            }
          }
          .labelStyle(.iconOnly)
          .buttonStyle(.borderless)
        }
        .padding(Spacing.space2)
        .background(ShadowColor.surfaceWell, in: RoundedRectangle(cornerRadius: Radius.md))
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text("Passage comments", tableName: "ChatComposer"))
  }

  private func passage(_ chip: ChatPassageChip) -> some View {
    VStack(alignment: .leading, spacing: Spacing.space05) {
      ChatPassageReference(chapter: chip.passage.chapter, first: chip.firstParagraph, last: chip.lastParagraph)
      Text(verbatim: chip.passage.quote).shadowFont(.footnote).foregroundStyle(ShadowColor.textPrimary).lineLimit(2)
      if chip.isStale {
        Text("changed — select it again", tableName: "ChatComposer").shadowFont(.caption).foregroundStyle(ShadowColor.warningText)
      } else if !chip.passage.comment.isEmpty {
        Text(verbatim: chip.passage.comment).shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary).lineLimit(2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
  }
}

struct ChatPassageReference: View {
  let chapter: Int
  let first: Int
  let last: Int

  var body: some View {
    reference.shadowFont(.caption).foregroundStyle(ShadowColor.textSecondary)
  }

  private var reference: Text {
    first == last ? Text("Ch \(chapter) · ¶\(first)", tableName: "ChatComposer") : Text("Ch \(chapter) · ¶\(first)–\(last)", tableName: "ChatComposer")
  }
}
