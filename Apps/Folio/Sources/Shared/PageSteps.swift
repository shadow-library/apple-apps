import FolioCore
import Foundation
import Observation

/// The history of a window: what Undo and Redo take next on the page it shows. The words of the text have a history of their own, which every window that shows them
/// shares; everything else, such as the title, the icon, and the rows and cells of a database, is kept here. Whatever offers Undo or Redo goes through this, and the
/// window's undo manager, which the Edit menu asks while no text has the caret, hears of every step made in the window.
@MainActor
@Observable
final class PageSteps {
  struct Step {
    /// Tells the step from every other, however often it is undone and redone.
    let number: Int
    let name: LocalizedStringResource
    /// When it was made, redone or undone last.
    let time: Int
    fileprivate let takeBack: @MainActor () -> Void
  }

  /// The page on screen when something was begun, since a change can end after its page has gone.
  struct Turn: Equatable {
    fileprivate let number: Int
  }

  private(set) var done: [Step] = []
  private(set) var undone: [Step] = []
  /// When something new was done last in this window, in the text or around it.
  private var newest = 0
  private weak var text: PageEditorModel?
  @ObservationIgnored weak var manager: (any StepManager)? {
    didSet { if manager !== oldValue { empty(oldValue) } }
  }
  @ObservationIgnored private var entries = Entries()
  /// The manager that is only being rid of entries that are gone, and asks for no step.
  @ObservationIgnored private var swept: (any StepManager)?
  @ObservationIgnored private var view: UUID?
  @ObservationIgnored private var turns = 0
  /// The step that is being taken back, and whether that is to undo it.
  @ObservationIgnored private var running: (number: Int, isUndo: Bool)?
  /// Counts what was undone and redone.
  @ObservationIgnored private var taken = 0

  private static var clock = 0

  /// Later than every moment before, in all windows, since they can show the same text.
  static func now() -> Int {
    clock += 1
    return clock
  }

  var turn: Turn { Turn(number: turns) }

  var next: UndoTurn {
    UndoTurn(text: text?.ends ?? UndoTurn.Ends(), page: UndoTurn.Ends(done: done.last?.time, undone: undone.last?.time), newest: newest)
  }

  /// Handed to every text view of the page.
  var textUndo: BlockTextUndo {
    BlockTextUndo(
      canUndo: { [weak self] in self?.next.undo != nil }, canRedo: { [weak self] in self?.next.redo != nil }, undo: { [weak self] in self?.undo() },
      redo: { [weak self] in self?.redo() }, undoName: { [weak self] in self?.next.undo == .page ? self?.done.last?.name : nil },
      redoName: { [weak self] in self?.next.redo == .page ? self?.undone.last?.name : nil })
  }

  /// A page comes on screen, often before the one it takes the place of has gone. Its text can still have to be opened.
  func show(_ view: UUID, text: PageEditorModel?) {
    if self.view != view {
      clear()
      self.view = view
    }
    if let text { follow(text, in: view) }
  }

  /// The text of the page on screen is open, or was opened anew.
  func follow(_ text: PageEditorModel, in view: UUID) {
    guard self.view == view, text !== self.text else { return }
    self.text?.part(from: view)
    self.text = text
    text.join(self, in: view)
  }

  /// Undo acts on what is on screen, and a page that has gone is no target for it.
  func leave(_ view: UUID) { if self.view == view { clear() } }

  /// `name` is what the Edit menu adds to Undo. What takes a step back registers the opposite one before it returns, unless nothing was left to take back. Gives the
  /// step's number, or nil when its page has gone meanwhile.
  @discardableResult
  func register(_ name: LocalizedStringResource, since turn: Turn, takeBack: @escaping @MainActor () -> Void) -> Int? {
    guard turn == self.turn else { return nil }
    let time = Self.now()
    let step = Step(number: running?.number ?? time, name: name, time: time, takeBack: takeBack)
    if running?.isUndo == true { undone.append(step) } else { done.append(step) }
    if running == nil {
      begin(.page, name, at: time)
      text?.stepped(beside: self)
    }
    return step.number
  }

  /// New steps of the text were made in this window.
  func textStepped(_ count: Int, at time: Int) {
    for _ in 0..<count { begin(.text, at: time) }
    // The text keeps only so many of them.
    trim(.text, isUndo: true, to: text?.count(isUndo: true, since: newest) ?? 0, fromStart: true)
  }

  /// The text can have fewer steps left than were made here: another window took them back, or it is only read now.
  func textChanged() {
    for isUndo in [true, false] { trim(.text, isUndo: isUndo, to: text?.count(isUndo: isUndo, since: newest) ?? 0) }
  }

  func undo() { go(isUndo: true) }
  func redo() { go(isUndo: false) }

  /// The words typed into a field go from the manager once it is left, and what is gone can have been under them.
  func fieldLeft() { Task { [weak self] in self?.sweep() } }

  /// Takes one step back while it is what Undo would take next, so that it is not left to be undone again. False when something else was done since, which may be known
  /// only to the manager, such as the words typed into a field.
  func undo(step number: Int) -> Bool {
    sweep()
    guard next.undo == .page, let last = done.last, last.number == number else { return false }
    if manager?.canUndo == true, entries[true].last.map({ offers($0, isUndo: true) }) != true { return false }
    undo()
    return true
  }

  /// Through the manager wherever it would take the same step, so that its own order stays right. It would take another one after words were typed into a field, which
  /// are no step of the page, and after another window wrote in the text.
  private func go(isUndo: Bool) {
    sweep()
    while let history = isUndo ? next.undo : next.redo {
      let before = (taken, next)
      if let manager, let entry = entries[isUndo].last, !entry.isGone, entry.history == history, offers(entry, isUndo: isUndo) {
        if isUndo { manager.undo() } else { manager.redo() }
        drop([entry])
        if taken != before.0 { return }
      } else {
        let isTaken = run(history, isUndo: isUndo)
        trim(.page, isUndo: isUndo, to: isUndo ? done.count : undone.count)
        // A manager can hear of a step that is redone past it only as of a new one.
        if isTaken, !isUndo { enter(history, history == .page ? done.last?.name : nil) }
        if isTaken || next == before.1 { return }
      }
    }
  }

  /// False when nothing was left of the step.
  private func run(_ history: UndoTurn.History, isUndo: Bool) -> Bool {
    switch history {
    case .text:
      // The text passes over steps that nothing is left of, but not over one around it whose turn is before the next words.
      let limit = isUndo ? done.last?.time ?? .min : max(newest, undone.last?.time ?? .min)
      guard let text, isUndo ? text.undo(since: limit) : text.redo(since: limit) else { return false }
    case .page:
      guard let step = isUndo ? done.popLast() : undone.popLast() else { return false }
      running = (step.number, isUndo)
      step.takeBack()
      running = nil
      text?.endTyping()
      // The words of a field can be the same again by now, or the field gone.
      guard (isUndo ? undone : done).last?.number == step.number else { return false }
    }
    taken += 1
    return true
  }

  /// What is undone in a window is gone once something new is done in it.
  private func begin(_ history: UndoTurn.History, _ name: LocalizedStringResource? = nil, at time: Int) {
    newest = time
    if !undone.isEmpty { undone = [] }
    enter(history, name)
  }

  private func clear() {
    if let view { text?.part(from: view) }
    (view, text) = (nil, nil)
    (done, undone, newest) = ([], [], 0)
    turns += 1
    empty(manager)
  }

  // The undo manager

  /// One step as the undo manager holds it. One of the text has no name and stands for whichever is the text's last by then.
  private final class Entry {
    let history: UndoTurn.History
    let name: String
    /// False for a step that the manager made one with the words typed into a field at the same moment.
    var isAlone: Bool
    /// Its step is gone, but the manager still holds it.
    var isGone = false

    init(_ history: UndoTurn.History, _ name: LocalizedStringResource?, isAlone: Bool = true) {
      self.history = history
      self.name = name.map { String(localized: $0) } ?? ""
      self.isAlone = isAlone
    }
  }

  private struct Entries {
    private var toUndo: [Entry] = []
    private var toRedo: [Entry] = []

    subscript(isUndo: Bool) -> [Entry] {
      get { isUndo ? toUndo : toRedo }
      set { if isUndo { toUndo = newValue } else { toRedo = newValue } }
    }

    /// In place, since a page can be left with thousands of them.
    mutating func append(_ entry: Entry, isUndo: Bool) { if isUndo { toUndo.append(entry) } else { toRedo.append(entry) } }
  }

  /// Tells the manager of a new step, for which it forgets by itself what was undone.
  private func enter(_ history: UndoTurn.History, _ name: LocalizedStringResource?) {
    entries[false] = []
    add(Entry(history, name), isUndo: true, to: manager)
  }

  private func add(_ entry: Entry, isUndo: Bool, to manager: (any StepManager)?) {
    guard let manager else { return }
    entries.append(entry, isUndo: isUndo)
    if !manager.register(entry.name, for: entry, { [weak self] in self?.answer(entry) }) { entry.isAlone = false }
  }

  private func offers(_ entry: Entry, isUndo: Bool) -> Bool { entry.isAlone && manager?.offers(entry, isUndo: isUndo) == true }

  /// The manager undoes or redoes, and passes over a step that nothing is left of as well. What is registered meanwhile becomes what it takes next the other way. An
  /// entry that is gone stands for whichever step is next, so that no press does nothing, unless the press takes back words of a field with it.
  private func answer(_ entry: Entry) {
    if let swept { return mark(swept) }
    guard let isUndo = [true, false].first(where: { side in entries[side].contains { $0 === entry } }) else { return }
    entries[isUndo].removeAll { $0 === entry }
    if entry.isGone, !entry.isAlone { return }
    var history: UndoTurn.History? = entry.isGone ? (isUndo ? next.undo : next.redo) : entry.history
    while let current = history, !run(current, isUndo: isUndo) { history = isUndo ? next.undo : next.redo }
    trim(.page, isUndo: isUndo, to: isUndo ? done.count : undone.count)
    guard let history else {
      if let manager { mark(manager, isAlone: entry.isAlone) }
      return sweep()
    }
    add(Entry(history, history == .page ? (isUndo ? undone : done).last?.name : nil, isAlone: entry.isAlone), isUndo: !isUndo, to: manager)
  }

  /// After a redo for which nothing is registered the system's manager has an empty step to undo, which nobody could tell from another. So it gets one of ours, which is
  /// gone from the start. After such an undo it has none.
  private func mark(_ manager: any StepManager, isAlone: Bool = true) {
    guard manager.isRedoing else { return }
    let mark = Entry(.page, nil, isAlone: isAlone)
    mark.isGone = true
    add(mark, isUndo: true, to: manager)
  }

  private func trim(_ history: UndoTurn.History, isUndo: Bool, to count: Int, fromStart: Bool = false) {
    let held = entries[isUndo].filter { $0.history == history && !$0.isGone }
    let excess = max(held.count - count, 0)
    drop(Array(fromStart ? held.prefix(excess) : held.suffix(excess)))
  }

  private func drop(_ dropped: [Entry]) {
    for entry in dropped { entry.isGone = true }
    sweep()
  }

  private func empty(_ manager: (any StepManager)?) {
    for entry in entries[true] + entries[false] { entry.isGone = true }
    if manager === self.manager {
      sweep()
      return fieldLeft()
    }
    if let manager { sweep(manager) }
    entries = Entries()
  }

  /// Undoing from here sweeps as soon as the manager is done. The menu asks it with nothing of ours after that, so what goes meanwhile is swept on the next turn.
  private func sweep() {
    guard let manager, [true, false].contains(where: { entries[$0].last?.isGone == true }) else { return }
    if manager.isUndoing || manager.isRedoing { Task { [weak self] in self?.sweep() } } else { sweep(manager) }
  }

  /// Rids the manager of what is gone, by having it take that back while it stands for nothing. The system's goes on offering a step whose target is taken out while
  /// it undoes, so nothing is ever taken out, and what lies under other steps waits until it is on top.
  private func sweep(_ manager: any StepManager) {
    swept = manager
    // Redoing leaves its marks to be undone.
    for isUndo in [false, true] {
      var held = entries[isUndo]
      while let entry = held.last, entry.isGone, entry.isAlone, manager.offers(entry, isUndo: isUndo) {
        if isUndo { manager.undo() } else { manager.redo() }
        held.removeLast()
      }
      entries[isUndo] = held
    }
    swept = nil
  }
}

/// Which of a page's two histories the next Undo or Redo belongs to, so that one button takes back whatever was done last. Every step knows when it was made or
/// redone, and when it was undone.
nonisolated struct UndoTurn: Equatable {
  enum History { case text, page }

  /// When the newest step to undo was done, and the next to redo undone.
  struct Ends: Equatable {
    var done: Int?
    var undone: Int?
  }

  var text = Ends()
  var page = Ends()
  /// When something new was done last in the window. Words undone before that are gone for it, though another window can still bring them back.
  var newest = 0

  var undo: History? { Self.later(text.done, page.done) }
  var redo: History? { Self.later(text.undone.flatMap { $0 > newest ? $0 : nil }, page.undone) }

  private static func later(_ text: Int?, _ page: Int?) -> History? {
    guard let text else { return page == nil ? nil : .page }
    return page.map { $0 > text } ?? false ? .page : .text
  }
}
