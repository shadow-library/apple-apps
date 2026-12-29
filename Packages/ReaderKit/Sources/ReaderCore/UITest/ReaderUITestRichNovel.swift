import Foundation
import ShadowCore

/// One novel holding every kind of chapter content and every kind of picture a reading copy can carry.
public enum ReaderUITestRichNovel {
  static let id = "the-ember-ledger"

  static let gale = UITestPicture(width: 320, height: 200, sky: .init(28, 36, 74), horizon: .init(232, 150, 92), land: .init(16, 20, 34)).png
  static let quay = UITestPicture(width: 320, height: 200, sky: .init(120, 168, 196), horizon: .init(246, 224, 186), land: .init(52, 78, 70)).png
  static let portrait = UITestPicture(width: 200, height: 240, sky: .init(92, 60, 96), horizon: .init(236, 190, 170), land: .init(46, 30, 52)).png
  static let tower = UITestPicture(width: 240, height: 320, sky: .init(60, 96, 128), horizon: .init(214, 220, 214), land: .init(40, 52, 58)).png
  static let ledger = UITestPicture(width: 240, height: 240, sky: .init(96, 52, 32), horizon: .init(250, 200, 110), land: .init(58, 32, 22)).png

  static let firstChapter = """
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

    ![The gale over the quay](images/scenes/gale.png)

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

    | Rank | Bearer | Debt |
    |---|---|---|
    | First | Teodor Brask, harbormaster of Saltmere | Eleven minutes, repaid nightly at the tide bell |
    | Second | Ivo | One lantern |

    ```note Author’s note
    Thank you for reading. The next chapter arrives on Friday.
    ```

    [^1]: The harbor office counts the keeper too.
    """

  static let secondChapter = "Morning came in gray over the quay, and the twelfth line was blank again.\n\nShe signed it anyway."

  private static let wiki = """
    {"format":1,"entries":[
      {"id":"mara","kind":"character","name":"Mara","about":[{"from":1,"is":"The keeper who signs the ledger every night."}],
       "facts":[{"name":"Names signed","values":[{"from":1,"is":"Eleven"},{"from":2,"is":"Twelve"}]}],"images":[{"sha256":"\(ContentDigest.of(portrait).hex)","from":1}]},
      {"id":"tide-debt","kind":"concept","name":"The tide debt","about":[{"from":1,"is":"Minutes borrowed from the sea, repaid at the tide bell."}]},
      {"id":"blank-line","kind":"item","name":"The blank line","about":[{"from":2,"is":"The twelfth line empties itself each morning."}]}
    ]}
    """

  public static func package() throws(ReaderUITestSeedError) -> ReadingPackage {
    ReadingPackage(
      novel: try ReaderUITestCatalogSite.novelID(id), revision: "rev-1", title: "The Ember Ledger", author: "Ada Vale", tags: ["fantasy"],
      chapters: [try chapter("c1", 1, "The Twelfth Name", firstChapter), try chapter("c2", 2, "The Blank Line", secondChapter)],
      images: [
        image(.character, "images/characters/mara.png", portrait, position: 0), image(.reference, "images/references/tower.png", tower, position: 0),
        image(.reference, "images/references/ledger.png", ledger, position: 1),
        image(.scene, "images/scenes/gale.png", gale, chapter: 1, caption: "The gale over the quay", position: 0),
        image(.scene, "images/scenes/quay.png", quay, chapter: 2, caption: "The quay at dawn", position: 1),
      ],
      gallery: [
        GalleryEntry(
          kind: .known(.character), role: .known(.femaleLead), name: "Mara", description: "Ink on her cuffs, a keeper’s key on a cord.", firstChapter: 1,
          pictures: [GalleryPicture(sha256: .of(portrait), caption: "At the desk")]),
        GalleryEntry(
          kind: .known(.location), name: "The Harbor Tower", description: "Ninety-one steps to the lamp.", firstChapter: 1, pictures: [GalleryPicture(sha256: .of(tower))]),
        GalleryEntry(kind: .known(.item), name: "The Ember Ledger", description: "It writes back.", firstChapter: 1, pictures: [GalleryPicture(sha256: .of(ledger))]),
        GalleryEntry(kind: .known(.item), name: "The Twelfth Pen", firstChapter: 2, pictures: [GalleryPicture(sha256: .of(ledger), caption: "Still warm")]),
      ], wiki: wiki)
  }

  private static func chapter(_ id: String, _ number: Int, _ title: String, _ text: String) throws(ReaderUITestSeedError) -> PackageChapter {
    let data = Data(text.utf8)
    return PackageChapter(
      number: number, title: title, sourceID: try ReaderUITestCatalogSite.chapterID(id), sha256: .of(data), isVerified: true,
      words: text.split(whereSeparator: \.isWhitespace).count, markdown: data)
  }

  private static func image(
    _ role: BookImageRole, _ file: String, _ data: Data, chapter: Int? = nil, caption: String? = nil, position: Int
  ) -> PackageImage {
    PackageImage(role: role, file: file, chapterNumber: chapter, caption: caption, position: position, type: .png, sha256: .of(data), data: data)
  }
}
