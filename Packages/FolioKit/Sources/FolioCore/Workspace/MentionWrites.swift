import ShadowCore
import ShadowStore

/// What a call of `MentionWrites.link` changed, for taking it back.
public struct LinkedMentions: Sendable, Hashable {
  public let page: PageID
  public let count: Int
  let patch: BlockPatch
}

/// Turns words that only name a page into links to it, on the pages `Backlinks.unlinkedMentions` finds.
public struct MentionWrites: Sendable {
  private let workspace: FolioWorkspace

  public init(_ workspace: FolioWorkspace) {
    self.workspace = workspace
  }

  /// Links every place in the given blocks where the target's title stands as words of its own. Words that are a link already keep it, and code holds none.
  @discardableResult
  public func link(_ target: PageID, in blocks: [BlockID], of source: PageID) async throws(FolioError) -> LinkedMentions {
    try await workspace.write { moment, transaction in
      try PageWrites.requireUnlocked(source, in: transaction)
      let reads = IndexReads(transaction)
      guard let title = try reads.page(target)?.title, !title.isEmpty else { return LinkedMentions(page: source, count: 0, patch: BlockPatch()) }
      let base = try reads.blocks(of: source)
      let named = Set(blocks)
      var edited = base
      var count = 0
      for match in FindInPage(title, options: FindInPage.Options(wholeWords: true), in: base).matches where named.contains(match.block) && match.isReplaceable {
        guard base[match.block]?.type != .known(.code), let text = edited.text(at: match.place), text.slice(match.range).targets.isEmpty else { continue }
        edited.setText(text.restyled(match.range) { $0.target = .page(target) }, at: match.place)
        count += 1
      }
      try BlockWrites.commit(edited, from: base, at: moment, in: &transaction)
      return LinkedMentions(page: source, count: count, patch: BlockPatch(from: base, to: edited))
    }
  }

  /// Takes the links away again wherever the text is still as the link left it.
  public func undo(_ linked: LinkedMentions) async throws(FolioError) {
    try await workspace.write { moment, transaction in
      try PageWrites.requireUnlocked(linked.page, in: transaction)
      let base = try IndexReads(transaction).blocks(of: linked.page)
      try BlockWrites.commit(base.applying(linked.patch.inverse), from: base, at: moment, in: &transaction)
    }
  }
}
