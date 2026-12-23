import Foundation
import ShadowCore
import ShadowStore

/// The fixed libraries UI tests launch into, written through the domain and the typed records with ids derived from the scenario's name. Nothing reads
/// the device's clock, the network or a model.
public enum NovelForgeUITestScenario: String, CaseIterable, Sendable {
  /// Nothing written: the first-run welcome shows.
  case fresh
  /// One novel whose first chapter has a plan and a draft the author imported, and whose second chapter has a plan, so the reader, the editor, Checks,
  /// Waiting on you and the chat each have something to show without a model.
  case draftedChapter = "drafted-chapter"

  /// One novel holding every kind of chapter content and a picture of every kind of story bible entry; its pictures need a library on disk.
  case richNovel = "rich-novel"

  public static let idDomain = "com.shadow.library.novelforgekit.uitest-scenario"

  public var novel: UUID? {
    switch self {
    case .fresh: nil
    case .draftedChapter, .richNovel: derivedID(Self.idDomain, "\(rawValue).novel")
    }
  }

  /// Writes the scenario into an empty library; a library that already holds a novel is left alone.
  public func seed(_ store: VaultStore) async throws(DomainError) {
    guard let novel, try await !Self.holdsANovel(store) else { return }
    if self == .richNovel { return try await UITestRichNovel.seed(store, novel: novel) }
    try await store.writeDomain { transaction throws(DomainError) in
      try Library.create(NewNovel(title: UITestNovel.title, notes: UITestNovel.notes, wordTarget: UITestNovel.wordTarget), id: novel, in: &transaction)
      for (chapter, plan) in UITestNovel.plans.enumerated() { try transaction.create(try Self.plan(plan, chapter: chapter + 1, novel: novel)) }
    }
    _ = try await store.writeDomain { transaction throws(DomainError) in
      try ChapterDrafts.importDraft(novel: novel, chapter: 1, UITestNovel.firstDraft, base: nil, in: &transaction)
    }
  }

  private static func holdsANovel(_ store: VaultStore) async throws(DomainError) -> Bool {
    do {
      return try await store.read { transaction in try !transaction.states(ofKind: NovelForgeKind.novel.entityKind, scope: .vault).isEmpty }
    } catch {
      throw .store(error)
    }
  }

  private static func plan(_ content: ChapterPlanContent, chapter: Int, novel: UUID) throws(DomainError) -> ChapterPlanRecord {
    do throws(NovelForgeKeyError) {
      return try ChapterPlanRecord(novel: novel, chapter: chapter, content: content)
    } catch {
      throw .store(.invalidChange(error.errorDescription ?? error.code))
    }
  }
}

private enum UITestNovel {
  static let title = "The Lantern Ledger"
  static let notes = "A lighthouse keeper's apprentice finds the night log rewritten in her own hand."
  static let wordTarget = WordTarget(min: 500, max: 1500)

  static let plans = [
    ChapterPlanContent(
      title: "The Night Log", body: "Mara climbs the lighthouse at dusk and finds the night log rewritten in her own hand, the last page torn away."),
    ChapterPlanContent(title: "The Harbour Office", body: "Mara takes the torn log to the harbour office and learns who asked to see it last."),
  ]

  static let firstDraft = DraftImport(
    prose: """
      Mara climbed the lighthouse stairs at dusk, the lamp oil sloshing in its can and the wind pressing at the narrow windows. One hundred and four steps. \
      She counted them because counting kept her from thinking about the letter in her coat.

      The lamp room smelled of brass and paraffin. She trimmed the wick, wound the clockwork that turned the lens, and opened the night log to write the \
      hour, as she had every evening since old Keeper Ansel had let her carry the key.

      The last three weeks were written in her own hand. She did not remember writing any of them. The entries were neat and small and wrong: ships she \
      had never seen, a fog that had never come, and on the last line a single word, underlined twice. Below it the page had been torn away.

      Somewhere beneath her a door closed, softly, the way a door closes when someone does not want to be heard.
      """,
    title: "The Night Log")
}
