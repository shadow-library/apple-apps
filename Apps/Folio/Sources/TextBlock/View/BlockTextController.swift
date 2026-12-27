import CoreGraphics
import FolioCore
import Foundation
import Observation

/// Between the page and one text view. It keeps what the view holds and what the page knows the same, turns keys into events, and owns the menus and bars beside the
/// text. The page's text always wins, except while an input method is composing.
@MainActor
@Observable
final class BlockTextController {
  /// Everything the page and the window hand over, taken up anew with each update.
  struct Input {
    var text: RichText
    var theme: BlockTextTheme
    var looks: [InlineSpan: MentionLook] = [:]
    var isEditable = true
    var focus: BlockTextFocus?
    var undo: BlockTextUndo?
    var services: FolioServices?
    var window: FolioWindowModel?
    /// What the bars ask about the block itself, such as which kind it is.
    var commands: EditorCommandTarget?
    var onEvent: (BlockTextEvent) -> Void = { _ in }
  }

  /// How the view was last set.
  private struct Shown: Equatable {
    let theme: BlockTextTheme
    let looks: [InlineSpan: MentionLook]
    let isEditable: Bool

    init(_ input: Input) {
      theme = input.theme
      looks = input.looks
      isEditable = input.isEditable
    }
  }

  /// As of the last report to the page.
  private(set) var text: RichText
  private(set) var selection: Range<Int> = 0..<0
  /// The style asked for at this caret, until something is typed or the caret moves.
  private(set) var pending: InlineStyle?
  private(set) var isFocused = false
  /// Nothing is in the view, not even characters being composed.
  private(set) var isBlank: Bool
  private(set) var role: BlockTextStyle.Role
  private(set) var isEditable: Bool
  var menu: CaretMenu?
  var bar: TextBar?
  var dialog: TextDialog?

  @ObservationIgnored weak var surface: (any BlockTextSurface)?
  @ObservationIgnored private(set) var input: Input
  @ObservationIgnored private(set) var units: TextUnits
  @ObservationIgnored private(set) lazy var panel = CaretPanel()
  @ObservationIgnored var dismissedTrigger: Int?
  @ObservationIgnored var barTask: Task<Void, Never>?
  /// What follows a dialog that is on its way out, since two cannot be shown at once.
  @ObservationIgnored var nextDialog: TextDialog?
  @ObservationIgnored private var isApplying = false
  @ObservationIgnored private var isPlacing = false
  @ObservationIgnored private var wasComposing = false
  @ObservationIgnored private var isWaitingForUpdate = false
  @ObservationIgnored private var shown: Shown
  /// What the view was last told to set typed words in.
  @ObservationIgnored private var typed = InlineStyle.plain
  @ObservationIgnored private var focusToken: Int?
  /// Where Up and Down want to be, however short the lines between are.
  @ObservationIgnored private var column: CGFloat?

  init(_ input: Input) {
    self.input = input
    shown = Shown(input)
    text = input.text
    units = TextUnits(input.text)
    isBlank = input.text.isEmpty
    role = input.theme.style.role
    isEditable = input.isEditable
  }

  var isCode: Bool { role == .code }
  /// Blocks can be put in and turned into others only from a block's own line.
  var isLine: Bool {
    switch role {
    case .body, .heading, .quote: true
    case .code, .caption, .cell, .headerCell: false
    }
  }

  var today: CivilDate { input.services?.day.today ?? CivilDate(.now, in: .current) }

  var rendering: BlockTextRendering {
    BlockTextRendering(theme: input.theme, isEditable: input.isEditable) { [looks = input.looks] span in looks[span] ?? MentionLook(title: span.text) }
  }

  var typingStyle: InlineStyle { isCode ? .plain : pending ?? text.typingStyle(over: selection) }
  var selectionStyle: SelectionStyle { SelectionStyle(text, selection, typing: typingStyle) }

  func emit(_ event: BlockTextEvent) { input.onEvent(event) }

  // The view

  func attach(_ surface: any BlockTextSurface, _ input: Input) {
    self.surface = surface
    self.input = input
    shown = Shown(input)
    text = input.text
    units = TextUnits(text)
    apply { surface.show(rendering.attributed(text), selecting: 0..<0) }
    prepareTyping()
  }

  /// The view goes away. Another one can have taken its place already.
  func detach(_ old: any BlockTextSurface) {
    guard let surface, surface === old else { return }
    if surface.isComposing || wasComposing { report(from: surface) }
    self.surface = nil
    if isFocused {
      isFocused = false
      emit(.blurred)
    }
    close()
  }

  /// Takes up what the page shows now. It runs while SwiftUI updates its views, so nothing is reported from here.
  func update(_ new: Input) {
    input = new
    if role != new.theme.style.role { role = new.theme.style.role }
    if isEditable != new.isEditable { isEditable = new.isEditable }
    catchUp()
    // What follows moves the caret and can call the page back, which has to wait for the end of the update.
    Task { settle() }
  }

  /// After an update, or once the view is in a window.
  func settle() {
    placeCaret()
    if isWaitingForUpdate {
      isWaitingForUpdate = false
      if KeyHandoff.shared.isHolding(for: self) { KeyHandoff.shared.finish(self) }
    }
    // An undo can take the words away that the bar was for.
    if bar == .format, selection.isEmpty { hideBar() }
    refreshPanel()
  }

  /// The page's text and style, as soon as no input method is composing.
  private func catchUp() {
    guard let surface, !surface.isComposing, !wasComposing else { return }
    let wanted = Shown(input)
    guard input.text != text || wanted != shown else { return }
    let caret = text.offset(selection.lowerBound, in: input.text)..<text.offset(selection.upperBound, in: input.text)
    if input.text != text {
      text = input.text
      units = TextUnits(text)
      pending = nil
      if caret != selection { selection = caret }
      if isBlank != text.isEmpty { isBlank = text.isEmpty }
    }
    shown = wanted
    apply { surface.show(rendering.attributed(text), selecting: units.shown(caret)) }
    prepareTyping()
    surface.sizeChanged()
  }

  // What the owner does

  /// The view's text changed by typing, dictation, correction or anything else the system does.
  func textChanged() {
    guard !isApplying, let surface else { return }
    surface.sizeChanged()
    let isEmpty = surface.content.length == 0
    if isBlank != isEmpty { isBlank = isEmpty }
    guard !surface.isComposing else {
      if !wasComposing {
        wasComposing = true
        Compositions.shared.begin(self)
        closeMenu()
        emit(.composing(true))
      }
      return
    }
    report(from: surface)
  }

  func selectionChanged() {
    guard !isApplying, let surface, !surface.isComposing else { return }
    if wasComposing { return report(from: surface) }
    // The view moves its caret before it says that its text changed.
    guard surface.content.length == units.shownLength else { return }
    let new = text.fitted(units.range(surface.selectedUnits))
    guard new != selection else { return }
    selection = new
    pending = nil
    column = nil
    prepareTyping()
    if isFocused { emit(.selected(new)) }
    followTrigger(typed: false)
    offerBar(besideCaret: true)
  }

  func focusChanged(_ focused: Bool) {
    guard focused != isFocused else { return }
    isFocused = focused
    if focused {
      #if os(iOS)
        surface.flatMap { TouchFormatBar.of($0) }?.controller = self
      #endif
      emit(.focused)
      guard !isPlacing else { return }
      if let surface { selection = text.fitted(units.range(surface.selectedUnits)) }
      emit(.selected(selection))
      offerBar(besideCaret: true)
    } else {
      if let surface, wasComposing, !surface.isComposing { report(from: surface) }
      column = nil
      closeMenu()
      hideBar()
      if dialog == nil { emit(.blurred) }
    }
  }

  /// A key the view is about to answer. True when it must not: the key was answered here, or waits for the block the caret is on its way to.
  @discardableResult
  func press(_ key: TextKey) -> Bool {
    guard let surface, !surface.isComposing else { return false }
    let waiting: KeyHandoff.Key? =
      switch key {
      case .enter: .enter
      case .backspace: .backspace
      case .tab, .backtab: .tab(backward: key == .backtab)
      default: nil
      }
    if let waiting, KeyHandoff.shared.hold(waiting, from: self) { return true }
    return handle(key)
  }

  /// Whether a key is answered here now, so that the view must not do anything with it.
  func answers(_ key: TextKey) -> Bool {
    guard isEditable, let surface, !surface.isComposing else { return false }
    if let menu, menu.answers(key) { return true }
    let isCaret = selection.isEmpty
    switch key {
    case .enter, .softReturn, .tab, .backtab, .escape: return true
    case .backspace: return isCaret && selection.lowerBound == 0
    case .deleteForward: return isCaret && selection.lowerBound == text.length
    case .up: return isCaret && surface.isCaretInFirstLine
    case .down: return isCaret && surface.isCaretInLastLine
    case .left, .right: return isCaret && selection.lowerBound == (isForward(key, on: surface) ? text.length : 0)
    case .selectAll: return selection == 0..<text.length
    }
  }

  private func handle(_ key: TextKey) -> Bool {
    guard answers(key), let surface else { return false }
    if let menu, menu.answers(key) {
      answer(key, menu)
      return true
    }
    switch key {
    case .enter: move(.returned(selection))
    case .softReturn: surface.enter("\n", over: surface.selectedUnits)
    case .tab, .backtab:
      if isCode { indentCode(isBackward: key == .backtab) } else { move(.tab(backward: key == .backtab)) }
    case .escape:
      if case .link = bar { hideBar() } else { emit(.escape) }
    case .backspace: if isLine || isCode { move(.backspaceAtStart) }
    case .deleteForward: if isLine || isCode { move(.deleteAtEnd) }
    case .up: move(.leaveUp(x: leading(of: surface)))
    case .down: move(.leaveDown(x: leading(of: surface)))
    case .left, .right: move(isForward(key, on: surface) ? .leaveForward : .leaveBackward)
    case .selectAll: emit(.selectAll)
    }
    return true
  }

  /// Words the view is about to put in. False when they were kept back for the block the caret is on its way to.
  func willType(_ words: String) -> Bool {
    guard let surface, !surface.isComposing else { return true }
    if KeyHandoff.shared.hold(.words(words), from: self) { return false }
    prepareTyping()
    return true
  }

  func replay(_ key: KeyHandoff.Key) {
    guard let surface else { return }
    switch key {
    case .words(let words): surface.enter(words, over: surface.selectedUnits)
    case .enter: _ = handle(.enter)
    case .tab(let backward): _ = handle(backward ? .backtab : .tab)
    case .backspace:
      guard !handle(.backspace) else { return }
      let units = surface.selectedUnits
      surface.enter("", over: units.isEmpty ? max(units.lowerBound - 1, 0)..<units.upperBound : units)
    }
  }

  /// Takes the words that are still being composed as they are.
  func endComposing() { if wasComposing { surface?.endComposing() } }

  // Changes from the bars and menus

  func restyle(_ change: InlineStyleChange) {
    guard isEditable, !isCode else { return }
    if selection.isEmpty {
      pending = typingStyle.changed(change)
      prepareTyping()
    }
    emit(.restyle(selection, change))
  }

  func run(_ command: EditorCommand) {
    switch command {
    case .link: openLinkEditor()
    default: emit(.command(command))
    }
  }

  /// Puts text over a range and reports it as if it had been typed.
  func replace(_ range: Range<Int>, with new: RichText) {
    guard isEditable else { return }
    let caret = range.lowerBound + new.length
    change(to: text.replacing(range, with: new), selecting: caret..<caret)
  }

  func select(_ range: Range<Int>) {
    guard let surface else { return }
    let shown = units.shown(text.fitted(range))
    apply { surface.place(shown) }
    selection = units.range(shown)
    pending = nil
    prepareTyping()
    emit(.selected(selection))
  }

  /// Back to the text after one of its own dialogs.
  func takeKeyboardBack() {
    guard isEditable, let surface, surface.isKeyboardFree else { return }
    let range = units.shown(selection)
    surface.takeKeyboard()
    apply { surface.place(range) }
  }

  // Inside

  private func change(to new: RichText, selecting range: Range<Int>) {
    guard let surface else { return }
    let old = text
    text = new
    units = TextUnits(new)
    selection = range
    pending = nil
    isBlank = new.isEmpty
    apply { surface.show(rendering.attributed(new), selecting: units.shown(range)) }
    prepareTyping()
    surface.sizeChanged()
    tell(new, from: old)
  }

  /// The page has the text from here on, whatever its last update said.
  private func tell(_ new: RichText, from old: RichText) {
    input.text = new
    emit(.changed(new, from: old, selection: selection))
  }

  private func prepareTyping() {
    typed = typingStyle
    surface?.setTyping(rendering.attributes(for: typed))
  }

  private func apply(_ work: () -> Void) {
    let outer = isApplying
    isApplying = true
    work()
    isApplying = outer
  }

  private func report(from surface: any BlockTextSurface) {
    let endsComposing = wasComposing
    wasComposing = false
    Compositions.shared.end(self)
    let read = BlockTextRendering.text(in: surface.content, typed: typed)
    let new = isCode ? RichText(read.plain) : read
    let old = text
    if new != old {
      text = new
      units = TextUnits(new)
      pending = nil
      column = nil
      if isBlank != new.isEmpty { isBlank = new.isEmpty }
    }
    selection = new.fitted(units.range(surface.selectedUnits))
    if BlockTextRendering.hasForeignParts(surface.content) {
      apply { surface.show(rendering.attributed(new), selecting: units.shown(selection)) }
    }
    if new != old {
      // A sign or a space can complete a shortcut, and then the page's answer changes the text that the next key goes into.
      let isKey = selection.isEmpty && selection.lowerBound > 0 && new.length == old.length + 1
      if isKey, isLine, let last = new.slice(selection.lowerBound - 1..<selection.lowerBound).plain.first, Self.endsShortcut(last) {
        isWaitingForUpdate = true
        KeyHandoff.shared.begin(self, for: .milliseconds(60))
      }
      tell(new, from: old)
      surface.revealCaret()
      hideBar()
      followTrigger(typed: true)
    }
    prepareTyping()
    if endsComposing {
      emit(.composing(false))
      Task {
        catchUp()
        placeCaret()
      }
    }
  }

  nonisolated static func endsShortcut(_ character: Character) -> Bool { " `*_~)-\u{2014}\u{A0}".contains(character) }

  /// For what makes the page change the text or take the caret to another block: what is typed before the caret is where it belongs goes there with it.
  func move(_ event: BlockTextEvent) {
    isWaitingForUpdate = false
    closeMenu()
    hideBar()
    KeyHandoff.shared.begin(self)
    emit(event)
  }

  private func placeCaret() {
    guard let focus = input.focus, focus.token != focusToken, let surface, surface.isInWindow, isEditable, !surface.isComposing else { return }
    focusToken = focus.token
    let place = shownRange(of: focus.place, on: surface)
    let reached = units.range(place)
    apply { surface.place(place) }
    if !surface.hasKeyboard {
      isPlacing = true
      surface.takeKeyboard()
      isPlacing = false
      apply { surface.place(place) }
    }
    let isElsewhere = reached != requested(focus.place)
    // A page that answers a style asked for at this caret puts the caret where it is already.
    let kept = reached == selection ? pending : nil
    selection = reached
    pending = focus.typing.map { $0 == text.typingStyle(over: reached) ? nil : $0 } ?? kept
    prepareTyping()
    surface.revealCaret()
    if isElsewhere { emit(.selected(reached)) }
    emit(.placed(focus.token))
    KeyHandoff.shared.finish(self)
    switch focus.place {
    case .firstLine(let x), .lastLine(let x): column = x
    case .range: column = nil
    case .dialog(let dialog, let range): open(dialog, at: text.fitted(range))
    }
  }

  private func requested(_ place: BlockTextFocus.Place) -> Range<Int>? {
    switch place {
    case .range(let range), .dialog(_, let range): range
    case .firstLine, .lastLine: nil
    }
  }

  private func shownRange(of place: BlockTextFocus.Place, on surface: any BlockTextSurface) -> Range<Int> {
    switch place {
    case .range(let range), .dialog(_, let range): return units.shown(text.fitted(range))
    case .firstLine(let x), .lastLine(let x):
      let isLast = if case .lastLine = place { true } else { false }
      let unit = surface.unit(nearestTo: surface.isRightToLeft ? surface.width - x : x, inLastLine: isLast)
      return unit..<unit
    }
  }

  private func isForward(_ key: TextKey, on surface: any BlockTextSurface) -> Bool {
    (key == .right) != (TextDirection.isRightToLeft(text.plain) ?? surface.isRightToLeft)
  }

  private func leading(of surface: any BlockTextSurface) -> CGFloat {
    if let column { return column }
    let x = surface.caretRect.midX
    return surface.isRightToLeft ? surface.width - x : x
  }

  private func indentCode(isBackward: Bool) {
    guard let surface, let edit = CodeIndent.edit(text.plain, selection, isBackward: isBackward) else { return }
    if edit.range == selection, selection.isEmpty { return surface.enter(edit.words, over: surface.selectedUnits) }
    change(to: text.replacing(edit.range, with: RichText(edit.words)), selecting: edit.selection)
  }
}
