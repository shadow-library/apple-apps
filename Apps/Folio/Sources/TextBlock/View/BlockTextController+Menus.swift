import Accessibility
import CoreGraphics
import FolioCore
import Foundation

/// The small bar beside the text: what can be done with the selected words, or with the link or mention the caret is in.
nonisolated enum TextBar: Hashable {
  case format
  case link(InlineItem)
}

extension BlockTextController {
  // The menu

  /// Opens, searches or closes the menu for what stands before the caret. Moving the caret into an old slash opens nothing.
  func followTrigger(typed: Bool) {
    guard typed || menu != nil else { return }
    guard isFocused, isEditable, !isCode, selection.isEmpty, let trigger = TypingTrigger.before(selection.lowerBound, in: text, kinds) else {
      dismissedTrigger = nil
      return closeMenu()
    }
    if trigger.range.lowerBound == dismissedTrigger { return closeMenu() }
    dismissedTrigger = nil
    if let menu, menu.kind == trigger.kind, menu.range.lowerBound == trigger.range.lowerBound {
      menu.search(trigger.query, range: trigger.range)
    } else if typed {
      open(trigger.kind, range: trigger.range, query: trigger.query)
    } else {
      return closeMenu()
    }
    refreshPanel()
  }

  /// The block menu from a button, with nothing typed for it.
  func openBlockMenu() {
    guard isEditable, isLine else { return }
    if let menu, menu.kind == .command { return closeMenu() }
    open(.command, range: selection, query: "")
    refreshPanel()
  }

  func choose(_ item: CaretMenuItem) {
    guard let menu else { return }
    let range = menu.range
    closeMenu()
    switch item.action {
    case .command(let command): run(command, over: range)
    case .mention(let target, let label): mention(target, label: label, over: range)
    case .pickDate:
      if !range.isEmpty { replace(range, with: .empty) }
      dialog = .date(DateDraft(range: range.lowerBound..<range.lowerBound, value: DateValue(today)))
    case .createPage(let title): createPage(title, over: range)
    }
  }

  /// Escape: the menu stays away until something else is typed for it. The page has seen the same characters and is told as well.
  func dismissMenu() {
    guard let menu else { return }
    let wasTyped = !menu.range.isEmpty
    if wasTyped { dismissedTrigger = menu.range.lowerBound }
    closeMenu()
    if wasTyped { emit(.escape) }
  }

  func closeMenu() {
    guard let menu else { return }
    menu.close()
    self.menu = nil
    refreshPanel()
  }

  func answer(_ key: TextKey, _ menu: CaretMenu) {
    switch key {
    case .up: menu.move(by: -1)
    case .down: menu.move(by: 1)
    case .escape: dismissMenu()
    default: if let item = menu.chosen() { choose(item) }
    }
    if key == .up || key == .down, let title = menu.highlighted?.title { AccessibilityNotification.Announcement(title).post() }
  }

  func close() {
    menu?.close()
    menu = nil
    barTask?.cancel()
    bar = nil
    panel.hide()
  }

  private var kinds: Set<TypingTrigger.Kind> { isLine ? [.command, .mention, .pageLink] : [.mention, .pageLink] }

  private func open(_ kind: TypingTrigger.Kind, range: Range<Int>, query: String) {
    menu?.close()
    hideBar()
    let opened = CaretMenu(kind, range: range, query: query, page: input.window?.navigator.page, workspace: input.services?.workspace, today: today)
    opened.changed = { [weak self] in self?.refreshPanel() }
    menu = opened
  }

  private func run(_ command: SlashCommand, over range: Range<Int>) {
    switch command.action {
    case .ask(.mentionPage):
      // The same menu that an `@` opens, so there is one way to look for a page.
      let needsSpace = range.lowerBound > 0 && text.slice(range.lowerBound - 1..<range.lowerBound).plain.last?.isWhitespace == false
      replace(range, with: RichText(needsSpace ? " @" : "@", text.typingStyle(over: range)))
      followTrigger(typed: true)
    case .ask(.mentionDate):
      if !range.isEmpty { replace(range, with: .empty) }
      dialog = .date(DateDraft(range: range.lowerBound..<range.lowerBound, value: DateValue(today)))
    default: move(.slash(command.id, trigger: range))
    }
  }

  func mention(_ target: InlineTarget, label: String, over range: Range<Int>) {
    if selection != range, TypingTrigger.before(selection.lowerBound, in: text, kinds)?.range != range { select(range) }
    move(.mention(target, label: label, trigger: range))
  }

  private func createPage(_ title: String, over range: Range<Int>) {
    guard let workspace = input.services?.workspace, let window = input.window else { return }
    let (words, parent) = (text.slice(range), window.navigator.page)
    window.perform { [weak self] in
      let made = try await PageWrites(workspace).createPage(PageDraft(title: title), in: try await Self.container(under: parent, workspace))
      // Whoever typed on meanwhile keeps the words; the page is there to be mentioned.
      guard let self, range.upperBound <= text.length, text.slice(range) == words else { return }
      mention(.page(made.page), label: title, over: range)
    }
  }

  /// Under the page that is open, or beside the others when that one cannot hold pages.
  private static func container(under page: PageID?, _ workspace: FolioWorkspace) async throws -> PageContainer {
    guard let page, let reference = try await workspace.read({ reads in try PageReferences.load([page], in: reads) })[page] else { return .workspace }
    return reference.standing == .live && reference.page?.variant.known == .page ? .page(page) : .workspace
  }

  // The bar

  /// Shows the bar that fits the selection, once it rests. `besideCaret` is false after typing, when nobody asked about the link the caret happens to be in.
  func offerBar(besideCaret: Bool) {
    barTask?.cancel()
    guard isFocused || !isEditable, fittingBar(besideCaret: besideCaret) != nil else { return hideBar() }
    if let bar, bar != fittingBar(besideCaret: besideCaret) { self.bar = nil }
    barTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(200))
      guard let self, !Task.isCancelled else { return }
      if surface?.isTracking == true { return offerBar(besideCaret: besideCaret) }
      bar = menu == nil && dialog == nil ? fittingBar(besideCaret: besideCaret) : nil
      refreshPanel()
    }
  }

  func hideBar() {
    barTask?.cancel()
    guard bar != nil else { return }
    bar = nil
    refreshPanel()
  }

  private func fittingBar(besideCaret: Bool) -> TextBar? {
    guard let surface, !surface.isComposing else { return nil }
    if let item = InlineItem.at(selection, in: text), selection.isEmpty ? besideCaret : item.range == selection && item.target.isMention { return .link(item) }
    return !selection.isEmpty && isEditable && !isCode && surface.usesPointer ? .format : nil
  }

  // Both

  func refreshPanel() {
    guard let surface, surface.isInWindow, dialog == nil else { return panel.hide() }
    if let menu, !menu.isEmpty {
      let start = units.shown(menu.range.lowerBound)
      panel.show(self, anchor: surface.caretRect(at: start), of: surface, isMenu: true)
    } else if menu == nil, let bar {
      let range: Range<Int> =
        switch bar {
        case .format: units.shown(selection)
        case .link(let item): units.shown(item.range)
        }
      panel.show(self, anchor: surface.rect(of: range), of: surface, isMenu: false)
    } else {
      panel.hide()
    }
  }
}

nonisolated extension InlineTarget {
  var isMention: Bool {
    switch self {
    case .page, .block, .date: true
    case .url: false
    }
  }
}
