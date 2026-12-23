import Foundation
import ShadowCore
import ShadowStore

/// What the `rich-novel` scenario holds. The reading copy exported from it is `Fixtures/export/rich-novel.shadownovel`, which the reading app's tests import.
enum UITestRichNovel {
  private struct Entry {
    let key: String
    let type: EntityType
    let name: String
    let appearance: String
    let notes: String
    let picture: Data
    let caption: String?
  }

  private static let sceneDomain = "rich-novel.image."

  private static let entries = [
    Entry(
      key: "mara", type: .character, name: "Mara Vell", appearance: "Ink on her cuffs, a keeper’s key on a cord.", notes: "She signed the twelfth line herself.",
      picture: UITestPicture(width: 200, height: 240, sky: .init(92, 60, 96), horizon: .init(236, 190, 170), land: .init(46, 30, 52)).png, caption: "At the desk"),
    Entry(
      key: "harbor_tower", type: .location, name: "The Harbor Tower", appearance: "Ninety-one steps to the lamp.", notes: "The debt is buried under the first step.",
      picture: UITestPicture(width: 240, height: 320, sky: .init(60, 96, 128), horizon: .init(214, 220, 214), land: .init(40, 52, 58)).png, caption: "From the quay"),
    Entry(
      key: "ember_ledger", type: .item, name: "The Ember Ledger", appearance: "Bound in scorched leather.", notes: "It cannot be burned.",
      picture: UITestPicture(width: 240, height: 240, sky: .init(96, 52, 32), horizon: .init(250, 200, 110), land: .init(58, 32, 22)).png, caption: nil),
    Entry(
      key: "lantern_guild", type: .faction, name: "The Lantern Guild", appearance: "Grey coats, a brass lamp on the collar.", notes: "They sold the first page.",
      picture: UITestPicture(width: 240, height: 200, sky: .init(70, 74, 82), horizon: .init(210, 206, 180), land: .init(34, 38, 44)).png, caption: "The night watch"),
  ]

  private static let gale = UITestPicture(width: 320, height: 200, sky: .init(28, 36, 74), horizon: .init(232, 150, 92), land: .init(16, 20, 34)).png
  private static let quay = UITestPicture(width: 320, height: 200, sky: .init(120, 168, 196), horizon: .init(246, 224, 186), land: .init(52, 78, 70)).png

  static func seed(_ store: VaultStore, novel: UUID) async throws(DomainError) {
    try await store.writeDomain { transaction throws(DomainError) in
      try Library.create(NewNovel(title: "The Ember Ledger", notes: "A ledger that writes back."), id: novel, in: &transaction)
      do throws(StoreError) {
        for entry in entries {
          _ = try EntityRecord(novel: novel, entity: entry.key, type: .known(entry.type), name: entry.name, notes: entry.notes, appearance: entry.appearance)
            .create(in: &transaction)
        }
      } catch {
        throw .store(error)
      }
    }
    try await seedImages(store, novel: novel)
    for (chapter, title, prose) in [(1, "The Twelfth Name", firstChapter), (2, "The Blank Line", secondChapter)] {
      _ = try await store.writeDomain { transaction throws(DomainError) in
        try ChapterDrafts.importDraft(novel: novel, chapter: chapter, DraftImport(prose: prose, title: title), base: nil, in: &transaction)
      }
    }
  }

  private static func seedImages(_ store: VaultStore, novel: UUID) async throws(DomainError) {
    do throws(ImageError) {
      let images = try NovelImages(store: store)
      for entry in entries { try await images.put(entry.picture, in: .entity(entry.key), of: novel, caption: entry.caption, key: image(entry.key)) }
      try await images.put(gale, in: .scene(chapter: 1), of: novel, caption: "The gale over the quay", key: image("gale"))
      try await images.put(quay, in: .scene(chapter: 2), of: novel, caption: "The quay at dawn", key: image("quay"))
    } catch {
      throw .store(.invalidChange(error.errorDescription ?? error.code))
    }
  }

  private static func image(_ name: String) -> String {
    derivedID(NovelForgeUITestScenario.idDomain, sceneDomain + name).uuidString.lowercased()
  }

  private static let firstChapter = """
    Mara set the ledger on the desk and the lamp *dimmed*, as if it were **listening**. ~~Eleven~~ Twelve names[^1] stood where eleven had been.

    ```system Status Window
    [You have opened the **Ember Ledger**.]

    | Attribute | Value | Change |
    |:----------|------:|:------:|
    | Strength  | 12 | +1 |
    | Focus     | 31 | **+4** |
    | Luck      | ? | — |

    New skill: *Read the Ash*
    ```

    She read it twice. The numbers did not move, but the ink did.

    \(ImageMarkup.markdown(caption: "The gale over the quay", target: ImageMarkup.target(of: image("gale"))))

    Outside, the gale had found the harbor.

    ```letter To the keeper
    Mara,
    Do not sign the twelfth line.

    *— T.*
    ```

    ***

    The guild had been awake for hours.

    ```chat Lantern Guild
    Teo: Is the lamp still lit?
    Mara: Barely. It reads **names**.
    Ivo: Then close the book.
    ```

    What the ledger could do, as far as anyone knew:

    - It keeps names
      - the living
      - the owed
    - It never forgets a debt

    > Pay what is written.

    | Rank | Bearer | Debt |
    |---|---|---|
    | First | Teodor Brask, harbormaster of Saltmere | Eleven minutes, repaid nightly at the tide bell |
    | Second | Ivo | One lantern |

    ```note Author’s note
    Thank you for reading. The next chapter arrives on Friday.
    ```

    [^1]: The harbor office counts the keeper too.
    """

  private static let secondChapter = "Morning came in gray over the harbor tower, and the twelfth line was blank again.\n\nShe signed it anyway."
}
