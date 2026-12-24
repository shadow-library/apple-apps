import FolioCore
import Foundation

/// A link being made or changed. The range is what it takes the place of.
nonisolated struct LinkDraft: Hashable {
  let range: Range<Int>
  let title: String
  let address: String
  /// There is a link already, which can be taken away.
  let isLinked: Bool
}

/// A date being mentioned or changed.
nonisolated struct DateDraft: Hashable {
  let range: Range<Int>
  /// What stands there, empty for a new one.
  var words = ""
  let value: DateValue
}

/// What a text block asks in a dialog of its own.
nonisolated enum TextDialog: Hashable, Identifiable {
  case link(LinkDraft)
  case date(DateDraft)
  /// A web address or a mail address that is about to leave the app.
  case open(URL)

  var id: Self { self }

  var url: URL? { if case .open(let url) = self { url } else { nil } }

  /// What it is about in the text.
  var range: Range<Int>? {
    switch self {
    case .link(let draft): draft.range
    case .date(let draft): draft.range
    case .open: nil
    }
  }
}

nonisolated enum LinkOpening {
  /// The address as something the system may open. Only the web and mail; anything else in a page could start another app.
  static func url(_ address: String) -> URL? {
    guard let normalized = LinkAddress.normalized(address), let url = URL(string: normalized), let scheme = url.scheme?.lowercased() else { return nil }
    switch scheme {
    case "http", "https": return url.host()?.isEmpty == false ? url : nil
    case "mailto": return url
    default: return nil
    }
  }

  static func url(_ target: InlineTarget) -> URL? { if case .url(let address) = target { url(address) } else { nil } }
}

/// What can be done with a link or a mention.
nonisolated enum LinkAction: String, CaseIterable {
  case open, edit, copy, remove

  func title(for target: InlineTarget) -> LocalizedStringResource {
    switch (self, target) {
    case (.open, .url): LocalizedStringResource("Open Link", table: "TextBlock")
    case (.open, _): LocalizedStringResource("Open Page", table: "TextBlock")
    case (.edit, .date): LocalizedStringResource("Change Date…", table: "TextBlock")
    case (.edit, _): LocalizedStringResource("Edit Link…", table: "TextBlock")
    case (.copy, _): LocalizedStringResource("Copy Link", table: "TextBlock")
    case (.remove, .url): LocalizedStringResource("Remove Link", table: "TextBlock")
    case (.remove, _): LocalizedStringResource("Turn Into Text", table: "TextBlock")
    }
  }

  var systemImage: String {
    switch self {
    case .open: "arrow.up.right"
    case .edit: "pencil"
    case .copy: "doc.on.doc"
    case .remove: "xmark.circle"
    }
  }

  @MainActor
  static func offered(for item: InlineItem, by controller: BlockTextController) -> [LinkAction] {
    let fitting: [LinkAction] =
      switch item.target {
      case .url: [.open, .edit, .copy, .remove]
      case .page, .block: [.open, .remove]
      case .date: [.edit, .remove]
      }
    return fitting.filter { action in
      switch action {
      case .open: controller.canFollow(item.target)
      case .copy: LinkOpening.url(item.target) != nil
      case .edit, .remove: controller.isEditable
      }
    }
  }
}

nonisolated enum LinkWords {
  static func title(isLink: Bool) -> LocalizedStringResource {
    isLink ? LocalizedStringResource("Edit Link…", table: "TextBlock") : LocalizedStringResource("Add Link…", table: "TextBlock")
  }
}

/// Something VoiceOver offers for a text beside reading it.
struct SpokenAction {
  let name: String
  let perform: () -> Void
}

extension BlockTextController {
  /// Every link and mention with the place it takes in the view.
  var items: [(item: InlineItem, units: Range<Int>)] { InlineItem.all(in: text).map { ($0, units.shown($0.range)) } }

  /// The link or mention that a character of the view belongs to.
  func item(at unit: Int) -> InlineItem? { items.first { $0.units.contains(unit) }?.item }

  var spokenActions: [SpokenAction] {
    InlineItem.all(in: text).filter { canFollow($0.target) }.map { item in
      let title = title(of: item)
      let name =
        if case .date = item.target { String(localized: "Change “\(title)”", table: "TextBlock") } else { String(localized: "Open “\(title)”", table: "TextBlock") }
      return SpokenAction(name: name) { [weak self] in self?.follow(item.target, at: item.range) }
    }
  }

  /// What the owner sees of it, which for a mention can be another title than the one it was written with.
  func title(of item: InlineItem) -> String { input.looks.first { $0.key.style.target == item.target && $0.key.text == item.words }?.value.title ?? item.words }

  /// A click on a mention takes all of it, since there is no caret inside.
  func pick(_ item: InlineItem) {
    select(item.range)
    offerBar(besideCaret: true)
  }

  func perform(_ action: LinkAction, on item: InlineItem) {
    switch action {
    case .open: follow(item.target, at: item.range)
    case .edit: openEditor(of: item)
    case .copy: if let url = LinkOpening.url(item.target) { copy(url) }
    case .remove: unlink(item.range)
    }
  }

  /// For the selected words, the link the caret is in, or a new link at the caret.
  func openLinkEditor() {
    guard isEditable, !isCode else { return }
    let item = InlineItem.at(selection, in: text)
    if let item, item.target.isMention, selection == item.range || selection.isEmpty { return openEditor(of: item) }
    guard let link = text.link(at: selection) else {
      dialog = .link(LinkDraft(range: selection, title: text.slice(selection).plain, address: "", isLinked: false))
      return
    }
    dialog = .link(LinkDraft(range: link.range, title: text.slice(link.range).plain, address: link.url, isLinked: true))
  }

  /// Changes what a link or a mention points to.
  func openEditor(of item: InlineItem) {
    guard isEditable else { return }
    hideBar()
    switch item.target {
    case .url(let address): dialog = .link(LinkDraft(range: item.range, title: item.words, address: address, isLinked: true))
    case .date(let value): dialog = .date(DateDraft(range: item.range, words: item.words, value: value))
    case .page, .block: dialog = .link(LinkDraft(range: item.range, title: item.words, address: "", isLinked: false))
    }
  }

  func open(_ asked: BlockTextDialog, at range: Range<Int>) {
    switch asked {
    case .link: openLinkEditor()
    case .date: dialog = .date(DateDraft(range: range, words: text.slice(range).plain, value: DateValue(today)))
    case .page:
      replace(range, with: RichText("@", text.typingStyle(over: range)))
      followTrigger(typed: true)
    }
  }

  /// Follows a link or a mention: pages inside the app, the web only after its whole address was shown.
  func follow(_ target: InlineTarget, at range: Range<Int>) {
    hideBar()
    switch target {
    case .page, .block: emit(.open(target))
    case .date(let value): if isEditable { dialog = .date(DateDraft(range: range, words: text.slice(range).plain, value: value)) }
    case .url(let address): if let url = LinkOpening.url(address) { dialog = .open(url) }
    }
  }

  func leaveDialog(for next: TextDialog) {
    nextDialog = next
    dialog = nil
  }

  func dialogClosed() {
    if let next = nextDialog {
      nextDialog = nil
      dialog = next
    } else if dialog == nil {
      takeKeyboardBack()
    }
  }

  /// Where the words of a dialog are.
  func anchor(of dialog: TextDialog) -> CGRect? { surface?.rect(of: units.shown(text.fitted(dialog.range ?? selection))) }

  func canFollow(_ target: InlineTarget) -> Bool {
    switch target {
    case .page, .block: true
    case .date: isEditable
    case .url(let address): LinkOpening.url(address) != nil
    }
  }

  /// Keeps the words and takes the link away; a mention becomes its words.
  func unlink(_ range: Range<Int>) {
    guard isEditable else { return }
    hideBar()
    if let item = InlineItem.at(range, in: text), item.target.isMention {
      var style = text.slice(range).spans.first?.style ?? .plain
      style.target = nil
      replace(range, with: RichText(title(of: item), style))
    } else {
      select(range)
      emit(.restyle(range, .link(nil)))
    }
  }

  /// Puts a link in place of its draft. Words that were not changed keep their style.
  func apply(_ draft: LinkDraft, address typed: String, title: String) {
    guard isEditable, let address = LinkAddress.normalized(typed) else { return }
    let range = place(of: draft.range, with: draft.title)
    let old = text.slice(range)
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard title.isEmpty || title != old.plain || old.spans.contains(where: \.style.isMention) else {
      select(range)
      return emit(.restyle(range, .link(.url(address))))
    }
    var style = old.spans.first?.style ?? text.typingStyle(over: range)
    style.target = .url(address)
    replace(range, with: RichText(title.isEmpty ? typed.trimmingCharacters(in: .whitespacesAndNewlines) : title, style))
  }

  func apply(_ draft: LinkDraft, page: PageID, title: String) {
    guard isEditable else { return }
    mention(.page(page), label: title, over: place(of: draft.range, with: draft.title))
  }

  /// Without a date the mention goes away.
  func apply(_ draft: DateDraft, _ value: DateValue?) {
    guard isEditable else { return }
    let range = place(of: draft.range, with: draft.words)
    guard let value else { return range.isEmpty ? () : replace(range, with: .empty) }
    mention(.date(value), label: DateText.string(value), over: range)
  }

  /// Where the answer of a dialog goes. The words can have changed behind it, from another device for one; then it goes to the caret and writes over nothing.
  private func place(of range: Range<Int>, with words: String) -> Range<Int> {
    let stands = range.upperBound <= text.length && text.slice(range).plain == words
    return stands ? range : selection.upperBound..<selection.upperBound
  }
}
