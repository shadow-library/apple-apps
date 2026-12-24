import Foundation
import ShadowCore

/// How far this device's own writes had come when a page was read. Two readings of one store are told apart by it, which their blocks cannot always do.
public struct ReadingMark: Hashable, Sendable {
  let replica: String
  let sequence: Int64

  func isOlder(than other: ReadingMark) -> Bool { replica == other.replica && sequence < other.sequence }
}

/// A page's blocks as one read of the store found them.
public struct StoredBlocks: Sendable, Equatable {
  public let tree: BlockTree
  /// Nil for blocks that were not read from a store.
  public let mark: ReadingMark?

  public init(_ tree: BlockTree, mark: ReadingMark? = nil) {
    self.tree = tree
    self.mark = mark
  }

  public static func == (lhs: StoredBlocks, rhs: StoredBlocks) -> Bool {
    lhs.mark == rhs.mark && lhs.tree == rhs.tree && lhs.tree.versions == rhs.tree.versions && lhs.tree.attributeVersions == rhs.tree.attributeVersions
  }
}

/// What a save writes: the page as it was edited when the save began.
public struct PendingCommit: Sendable {
  public let edited: BlockTree
  public let base: BlockTree
}

/// What a save wrote.
public struct CommitReceipt: Sendable, Equatable {
  /// The versions of the written texts.
  public internal(set) var versions: [BlockID: TextVersion]
  /// Those of the written captions and cells.
  var attributeVersions: [BlockID: AttributeVersions] = [:]
  public internal(set) var mark: ReadingMark?

  public init(versions: [BlockID: TextVersion] = [:], mark: ReadingMark? = nil) {
    self.versions = versions
    self.mark = mark
  }
}

struct CommitProgress: Sendable {
  var pending: PendingCommit?
  /// The newest page read while a save was running, taken up once it is done.
  var waiting: StoredBlocks?
  var last: ReadingMark?
}

extension EditorState {
  public var isSaving: Bool { sync.pending != nil }

  /// Takes what has to be written, or nil when nothing has or a save is running. End it with `committed` or `commitFailed`; editing goes on meanwhile.
  public mutating func beginCommit() -> PendingCommit? {
    guard sync.pending == nil, isDirty else { return nil }
    let commit = PendingCommit(edited: tree, base: base)
    sync.pending = commit
    return commit
  }

  /// Counts exactly what the save wrote as stored. What was edited since stays to be written.
  public mutating func committed(_ receipt: CommitReceipt) {
    guard let pending = sync.pending else { return }
    sync.pending = nil
    sync.last = receipt.mark ?? sync.last
    base = pending.edited
    base.take(receipt)
    tree.take(receipt)
    dirtyBlocks = Set(BlockPatch(from: base, to: tree).entries.keys)
    guard let waiting = sync.waiting else { return }
    sync.waiting = nil
    guard let mark = waiting.mark, let written = receipt.mark, mark.isOlder(than: written) else {
      rebase(onto: waiting)
      return
    }
    // Read before the save, which wrote over it what the editor had changed.
    var stored = pending.edited.rebased(from: pending.base, onto: waiting.tree)
    stored.take(receipt)
    rebase(onto: StoredBlocks(stored, mark: written))
  }

  /// Keeps everything to be written again.
  public mutating func commitFailed() {
    sync.pending = nil
    guard let waiting = sync.waiting else { return }
    sync.waiting = nil
    rebase(onto: waiting)
  }

  /// Follows the page as it is stored now: what was edited here stays, everything else becomes as stored, and the caret stays with its words. Undoing changes nothing
  /// that came from elsewhere. False when nothing on the page changed; a reading from before the last save is passed over, since a newer one follows it.
  @discardableResult
  public mutating func rebase(onto stored: StoredBlocks) -> Bool {
    guard stored.tree.page == page else { return false }
    if let mark = stored.mark, let last = sync.last, mark.isOlder(than: last) { return false }
    guard sync.pending == nil else {
      sync.waiting = stored
      return false
    }
    let before = tree
    let isClean = dirtyBlocks.isEmpty
    tree = isClean ? stored.tree : tree.rebased(from: base, onto: stored.tree)
    base = stored.tree
    if !isClean { dirtyBlocks = Set(BlockPatch(from: base, to: tree).entries.keys) }
    guard tree != before else { return false }
    typing = nil
    let style = caretStyle?.style
    let moved = relocated(selection, from: before)
    land(moved)
    if let style, case .text(let caret) = selection, caret.isCaret { caretStyle = CaretStyle(selection: caret, style: style) }
    return true
  }

  private func relocated(_ selection: EditorSelection, from before: BlockTree) -> EditorSelection {
    switch selection {
    case .none: return .none
    case .blocks(let ids):
      let left = ids.filter(tree.contains)
      return left.isEmpty && !ids.isEmpty ? remaining(near: ids[0], in: before) : .blocks(left)
    case .text(let current):
      guard let text = tree.text(at: current.place), let old = before.text(at: current.place) else {
        return tree.contains(current.place.block) ? .blocks([current.place.block]) : remaining(near: current.place.block, in: before)
      }
      guard text != old else { return selection }
      let lower = old.offset(current.range.lowerBound, in: text)
      return .text(TextSelection(current.place, lower..<max(lower, old.offset(current.range.upperBound, in: text))))
    }
  }

  /// The end of the text above a block that is gone, or the start of the text below it.
  private func remaining(near id: BlockID, in before: BlockTree) -> EditorSelection {
    let order = before.ordered
    guard let index = order.firstIndex(of: id) else { return .none }
    let isText = { (id: BlockID) in tree.type(of: id)?.hasText ?? false }
    if let above = order[..<index].last(where: isText) { return tree.focus(on: above, atEnd: true) }
    return order[index...].first(where: isText).map { tree.focus(on: $0, atEnd: false) } ?? .none
  }
}
