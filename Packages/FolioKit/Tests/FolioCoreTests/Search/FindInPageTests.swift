import Foundation
import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("FindInPage", TestTimeLimit.quick)
struct FindInPageTests {
  private static func tree(_ texts: String...) -> BlockTree { BlockTree(.new(), texts.map { BlockBranch(Block(.paragraph, RichText($0))) }) }
  private static func texts(_ tree: BlockTree) -> [String] { tree.ordered.compactMap { tree[$0]?.text.plain } }

  @Test func shouldFindInReadingOrderAndGoRound() throws {
    let nested = BlockBranch(Block(.toggle, RichText("One")), [BlockBranch(Block(.paragraph, RichText("one and one")))])
    let tree = BlockTree(.new(), [nested, BlockBranch(Block(.divider)), BlockBranch(Block(.paragraph, RichText("none")))])
    let find = FindInPage("ONE", in: tree)
    #expect(find.matches.map(\.range) == [0..<3, 0..<3, 8..<11, 1..<4])
    #expect(find.next(after: nil) == find.matches.first && find.previous(before: nil) == find.matches.last)
    #expect(find.next(after: find.matches[3]) == find.matches[0] && find.previous(before: find.matches[0]) == find.matches[3])
    #expect(find.next(after: find.matches[1]) == find.matches[2])
    #expect(find.first(from: tree.ordered[1], offset: 4) == find.matches[2])
    #expect(find.first(from: tree.ordered[2]) == find.matches[3])
    #expect(find.first(from: tree.ordered[3], offset: 2) == find.matches[0])
    let none = FindInPage("absent", in: tree)
    #expect(none.matches.isEmpty && none.next(after: find.matches[0]) == nil && none.previous(before: nil) == nil && none.first(from: tree.ordered[0]) == nil)
    #expect(FindInPage("", in: tree).matches.isEmpty)
  }

  @Test func shouldMindCaseAndWholeWordsWhenAsked() {
    let tree = Self.tree("Cat concat cat caf\u{E9}", "\u{732B}\u{306F}\u{732B}")
    func count(_ text: String, _ options: FindInPage.Options) -> Int { FindInPage(text, options: options, in: tree).matches.count }
    #expect(count("cat", .init()) == 3 && count("cat", .init(matchesCase: true)) == 2 && count("cat", .init(wholeWords: true)) == 2)
    #expect(count("cat", .init(matchesCase: true, wholeWords: true)) == 1)
    #expect(count("cafe", .init()) == 1 && count("cafe", .init(matchesCase: true)) == 0)
    #expect(count("\u{732B}", .init(wholeWords: true)) == 2, "a script without spaces has no whole words to ask for")
  }

  @Test func shouldReplaceOneOrAll() throws {
    let tree = Self.tree("a cat, a Cat", "cats")
    let find = FindInPage("cat", in: tree)
    let one = find.replacing(find.matches[1], with: "dog", in: tree)
    #expect(Self.texts(one) == ["a cat, a dog", "cats"])
    #expect(find.replacing(find.matches[1], with: "x", in: one) == one, "a match that is not there any more changes nothing")
    let all = find.replacingAll(with: "concat", in: tree)
    #expect(Self.texts(all.tree) == ["a concat, a concat", "concats"] && all.count == 3)
    let none = find.replacingAll(with: "", in: Self.tree("nothing"))
    #expect(none.count == 0)
    #expect(Self.texts(find.replacingAll(with: "", in: tree).tree) == ["a , a ", "s"])
  }

  @Test func shouldKeepStylesAndLeaveMentionsAlone() {
    let bold = InlineStyle(marks: .bold)
    let mention = InlineStyle(target: .page(.new()))
    let text = RichText([InlineSpan("see ", .plain), InlineSpan("pl", bold), InlineSpan("an and ", .plain), InlineSpan("Plan", mention)])
    let tree = BlockTree(.new(), [BlockBranch(Block(.paragraph, text))])
    let find = FindInPage("plan", in: tree)
    #expect(find.matches.map(\.isReplaceable) == [true, false])
    let (edited, count) = find.replacingAll(with: "idea", in: tree)
    #expect(count == 1)
    #expect(edited[edited.roots[0]]?.text == RichText([InlineSpan("see ", .plain), InlineSpan("idea", bold), InlineSpan(" and ", .plain), InlineSpan("Plan", mention)]))
    #expect(find.replacing(find.matches[1], with: "x", in: tree) == tree)
  }

  @Test func shouldSearchCaptionsAndTableCellsInColumnOrder() throws {
    var picture = BlockAttributes()
    picture.caption = RichText("word below")
    var table = BlockAttributes()
    table.tableColumns = [TableColumn(id: "z"), TableColumn(id: "a")]
    var row = BlockAttributes()
    row.cells = ["a": RichText("second word"), "z": RichText("first word"), "gone": RichText("word of a removed column")]
    let tree = BlockTree(
      .new(), [BlockBranch(Block(.image, attributes: picture)), BlockBranch(Block(.table, attributes: table), [BlockBranch(Block(.tableRow, attributes: row))])])
    let find = FindInPage("word", in: tree)
    #expect(find.matches.map(\.part) == [.caption, .cell("z"), .cell("a")])
    let edited = find.replacingAll(with: "x", in: tree).tree
    let cells = try #require(edited[edited.ordered[2]]).attributes.cells
    #expect(cells["a"] == RichText("second x") && cells["z"] == RichText("first x") && edited[edited.roots[0]]?.attributes.caption == RichText("x below"))
  }

  @Test func shouldReplaceAsPlainTextDoes() throws {
    let pieces = ["ab", "a", "b", " ", "\u{E9}", "\u{1F468}\u{200D}\u{1F469}"]
    try forAll(iterations: 200) { generator in
      let spans = (0..<8).map { _ in
        InlineSpan(pieces[Int(generator.next() % 6)], generator.next() % 2 == 0 ? .plain : InlineStyle(marks: .italic))
      }
      let text = RichText(spans)
      let tree = BlockTree(.new(), [BlockBranch(Block(.paragraph, text))])
      let result = FindInPage("ab", options: .init(matchesCase: true), in: tree).replacingAll(with: "-", in: tree).tree
      #expect(result[result.roots[0]]?.text.plain == text.plain.replacingOccurrences(of: "ab", with: "-"))
    }
  }
}
