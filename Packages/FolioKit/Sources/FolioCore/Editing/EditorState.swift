import Foundation
import ShadowCore

/// A page being edited: its blocks, the selection, what can be undone and what is not stored yet. It is a value without a clock or a store. A screen sends it what
/// the owner does and draws what it says; a command that finds nothing to do returns nil and changes nothing.
public struct EditorState: Sendable {
  public static let undoLimit = 200

  public internal(set) var tree: BlockTree
  /// The page as it is stored, as far as this editor knows: what `tree` is compared with to find what has to be written.
  public internal(set) var base: BlockTree
  public internal(set) var selection: EditorSelection = .none
  /// Blocks whose nested blocks are hidden on this device. A command that puts the selection inside one opens it.
  public private(set) var folded: Set<BlockID>
  /// Marks each step made, undone or redone from now on, for a screen with a second history beside this one: with marks that only grow, the greater one was last. Typing
  /// that goes on keeps the mark it began with, so what is done beside the text has to end it (`endTyping`).
  public var stepMark = 0
  /// The blocks that differ from what is stored.
  public internal(set) var dirtyBlocks: Set<BlockID> = []

  let makeID: @Sendable () -> UUID
  var past = [EditStep]()
  var future = [EditStep]()
  /// Every step ever made, so that a screen can tell a command that made some from one that made none.
  public internal(set) var stepsMade = 0
  var typing: OpenTyping?
  var caretStyle: CaretStyle?
  var dismissedTrigger: TextSelection?
  /// Where the caret was when a command selected a block next to it instead of removing it at once.
  var comeback: Comeback?
  var sync = CommitProgress()

  public init(_ stored: StoredBlocks, folded: Set<BlockID> = [], makeID: @escaping @Sendable () -> UUID = { UUID.v7() }) {
    tree = stored.tree
    base = stored.tree
    self.folded = folded
    self.makeID = makeID
  }

  public init(_ tree: BlockTree, folded: Set<BlockID> = [], makeID: @escaping @Sendable () -> UUID = { UUID.v7() }) {
    self.init(StoredBlocks(tree), folded: folded, makeID: makeID)
  }

  public var page: PageID { tree.page }
  public var isDirty: Bool { !dirtyBlocks.isEmpty }
  public var canUndo: Bool { !past.isEmpty }
  public var canRedo: Bool { !future.isEmpty }
  /// The marks of the steps that Undo and Redo would take next: when the one was made or redone, and the other undone.
  public var undoMark: Int? { past.last?.mark }
  public var redoMark: Int? { future.last?.mark }
  public var undoCount: Int { past.count }
  /// How many of the steps can be redone that were undone after a mark.
  public func redoCount(since mark: Int = .min) -> Int { future.count { $0.mark > mark } }

  /// The text with the caret or the selected range in it.
  public var focusedText: RichText? {
    guard case .text(let selection) = selection else { return nil }
    return tree.text(at: selection.place)
  }

  // Selecting

  /// Takes over a selection the owner made. Offsets are moved off the middle of a character or a mention, and what does not exist is left out.
  @discardableResult
  public mutating func select(_ target: EditorSelection) -> EditorSelection {
    land(target)
  }

  /// The range with every character and mention it cuts taken whole, which is what a text view has to select or delete. Nil when the place holds no text.
  public func whole(_ range: Range<Int>, in place: TextPlace) -> Range<Int>? { tree.text(at: place)?.fitted(range) }

  /// Selects the shown blocks from one to another, whichever comes first.
  @discardableResult
  public mutating func selectBlocks(from first: BlockID, to last: BlockID) -> EditorSelection? {
    let shown = tree.shown(folded: folded)
    guard let start = shown.firstIndex(of: first), let end = shown.firstIndex(of: last) else { return nil }
    return land(.blocks(Array(shown[min(start, end)...max(start, end)])))
  }

  /// First all of the text the caret is in, then every block of the page.
  @discardableResult
  public mutating func selectAll() -> EditorSelection? {
    if case .text(let current) = selection, let text = focusedText, !text.isEmpty, current.range != 0..<text.length {
      return land(.text(TextSelection(current.place, 0..<text.length)))
    }
    guard !tree.isEmpty else { return nil }
    return land(.blocks(tree.shown(folded: folded)))
  }

  public mutating func setFolded(_ isFolded: Bool, _ id: BlockID) {
    guard isFolded else {
      folded.remove(id)
      return
    }
    guard tree[id]?.isFoldable ?? false else { return }
    folded.insert(id)
    let ids = selection.blockIDs
    guard ids.contains(where: { tree.isInside($0, id) }) else { return }
    let outside = ids.filter { !tree.isInside($0, id) }
    land(outside.isEmpty ? .caret(id, tree[id]?.text.length ?? 0) : .blocks(outside))
  }

  // Undoing

  /// Nil when nothing is left of what was done after a mark.
  @discardableResult
  public mutating func undo(since mark: Int = .min) -> EditorSelection? {
    while let step = past.last, step.mark > mark {
      past.removeLast()
      guard let taken = apply(step.patch.inverse) else { continue }
      future.append(EditStep(patch: taken.inverse, before: step.before, after: step.after, mark: stepMark))
      return arrive(step.before)
    }
    return nil
  }

  /// Nil when nothing is left of what was undone after a mark.
  @discardableResult
  public mutating func redo(since mark: Int = .min) -> EditorSelection? {
    while let step = future.last, step.mark > mark {
      future.removeLast()
      guard let made = apply(step.patch) else { continue }
      past.append(EditStep(patch: made, before: step.before, after: step.after, mark: stepMark))
      return arrive(step.after)
    }
    return nil
  }

  /// Something was done beside the text, so what is typed next is a step of its own.
  public mutating func endTyping() { typing = nil }

  /// Something new was done beside the text, in place of what was undone in it.
  public mutating func forgetUndone() {
    typing = nil
    future = []
  }

  /// What the patch changed now, or nil when other devices left nothing of it to change.
  private mutating func apply(_ patch: BlockPatch) -> BlockPatch? {
    let changed = tree.applying(patch)
    let made = BlockPatch(from: tree, to: changed)
    guard !made.isEmpty else { return nil }
    tree = changed
    noteChange(of: made.entries.keys)
    typing = nil
    comeback = nil
    return made
  }

  private mutating func arrive(_ target: EditorSelection) -> EditorSelection {
    let current = selection
    var landed = land(target)
    if landed == .none { landed = land(current) }
    dismissedTrigger = nil
    // The literal characters that come back must not open the menu again.
    if trigger != nil { dismissTrigger() }
    return landed
  }

  // What every command goes through

  /// Makes one undo step of a change, which returns the selection it asks for, or nil to refuse. Where it put blocks into a folded one, that one opens.
  mutating func perform(_ change: (inout BlockTree) -> EditorSelection?) -> EditorSelection? {
    var edited = tree
    guard let target = change(&edited) else { return nil }
    let patch = BlockPatch(from: tree, to: edited)
    guard !patch.isEmpty else { return target == selection ? nil : land(target) }
    tree = edited
    record(EditStep(patch: patch, before: selection, after: target, mark: stepMark))
    noteChange(of: patch.entries.keys)
    if !folded.isEmpty {
      for (id, entry) in patch.entries where entry.after.map({ $0.parent != entry.before?.parent }) ?? false { reveal(id) }
    }
    return land(target)
  }

  mutating func record(_ step: EditStep) {
    past.append(step)
    stepsMade += 1
    if past.count > Self.undoLimit { past.removeFirst(past.count - Self.undoLimit) }
    future = []
    typing = nil
    comeback = nil
  }

  mutating func noteChange(of ids: some Sequence<BlockID>) {
    for id in ids {
      if tree.placed[id] == base.placed[id] {
        dirtyBlocks.remove(id)
        tree.takeVersions(of: id, from: base)
      } else {
        dirtyBlocks.insert(id)
      }
    }
  }

  /// Selects what is left of a target and opens what hides it.
  @discardableResult
  mutating func land(_ target: EditorSelection) -> EditorSelection {
    switch target {
    case .none: selection = .none
    case .text(let wanted):
      if let text = tree.text(at: wanted.place) {
        selection = .text(TextSelection(wanted.place, text.fitted(wanted.range)))
      } else {
        selection = tree.contains(wanted.place.block) ? .blocks([wanted.place.block]) : .none
      }
    case .blocks(let ids):
      let ids = tree.inReadingOrder(Set(ids.filter(tree.contains)))
      selection = ids.isEmpty ? .none : .blocks(ids)
    }
    for id in selection.blockIDs { reveal(id) }
    if caretStyle.map({ .text($0.selection) != selection }) ?? false { caretStyle = nil }
    if comeback.map({ .blocks([$0.selected]) != selection }) ?? false { comeback = nil }
    return selection
  }

  mutating func reveal(_ id: BlockID) {
    guard !folded.isEmpty else { return }
    folded.subtract(tree.ancestors(of: id))
  }

  func newID() -> BlockID { BlockID(makeID()) }
}

struct EditStep: Sendable {
  var patch: BlockPatch
  var before: EditorSelection
  var after: EditorSelection
  let mark: Int
}

struct Comeback: Sendable {
  let selected: BlockID
  let caret: TextSelection
}

/// The style asked for at a caret before anything was typed there.
struct CaretStyle: Sendable {
  let selection: TextSelection
  let style: InlineStyle
}
