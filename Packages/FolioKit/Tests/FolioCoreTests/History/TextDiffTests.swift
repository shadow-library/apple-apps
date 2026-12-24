import ShadowTestSupport
import Testing

@testable import FolioCore

@Suite("TextDiff", TestTimeLimit.standard)
struct TextDiffTests {
  /// The pieces as one line: `[-gone-]` and `{+new+}`.
  static func line(_ diff: TextDiff) -> String {
    diff.pieces.map { piece in
      switch piece.change {
      case .same: piece.text.plain
      case .removed: "[-\(piece.text.plain)-]"
      case .added: "{+\(piece.text.plain)+}"
      }
    }.joined()
  }

  private static func line(_ old: String, _ new: String) -> String { line(TextDiff(from: RichText(old), to: RichText(new))) }

  @Test(arguments: [
    ("the quick fox", "the slow fox", "the [-quick-]{+slow+} fox"),
    ("the quick fox", "the fox", "the [-quick -]fox"),
    ("the fox", "the quick fox", "the {+quick +}fox"),
    ("one two three", "uno dos three", "[-one two-]{+uno dos+} three"),
    ("same", "same", "same"),
    ("", "new", "{+new+}"),
    ("old", "", "[-old-]"),
    ("", "", ""),
    ("a.b", "a,b", "a[-.-]{+,+}b"),
    ("line\nnext", "line\nlast", "line\n[-next-]{+last+}"),
    ("今天天气好", "今天天气很好", "今天天气{+很+}好"),
    ("naïve café", "naïve cafés", "naïve [-café-]{+cafés+}"),
    ("👨‍👩‍👧 family", "👩‍👧 family", "[-👨‍👩‍👧-]{+👩‍👧+} family"),
  ])
  func shouldCompareWordByWord(old: String, new: String, expected: String) {
    #expect(Self.line(old, new) == expected)
  }

  @Test func shouldCallAStyleAStyle() {
    let old = RichText([InlineSpan("half")])
    let new = RichText([InlineSpan("ha"), InlineSpan("lf", InlineStyle(marks: .bold))])
    let diff = TextDiff(from: old, to: new)
    #expect(diff.isRestyled && !diff.addsOrRemoves && !diff.isSame)
    #expect(diff.pieces == [DiffPiece(change: .same, text: new)])
  }

  @Test func shouldTellMentionsApartByTheirTarget() {
    let (first, second) = (PageID.new(), PageID.new())
    func text(_ page: PageID) -> RichText { RichText([InlineSpan("see "), InlineSpan("Plan", InlineStyle(target: .page(page)))]) }
    #expect(Self.line(TextDiff(from: text(first), to: text(second))) == "see [-Plan-]{+Plan+}")
    #expect(TextDiff(from: text(first), to: text(first)).isSame)
  }

  @Test func shouldHoldBothTexts() throws {
    let words = ["a", "bb", "c", " ", "  ", "\n", ".", "中", "é", "e\u{301}", "👍🏽"]
    try forAll { (generator: inout SeededGenerator) in
      func text(using generator: inout SeededGenerator) -> RichText {
        RichText(
          (0..<Int.random(in: 0...30, using: &generator)).map { _ in
            InlineSpan(words.randomElement(using: &generator) ?? "", InlineStyle(marks: Int.random(in: 0..<4, using: &generator) == 0 ? .bold : []))
          })
      }
      let (old, new) = (text(using: &generator), text(using: &generator))
      let diff = TextDiff(from: old, to: new)
      let after = diff.pieces.filter { $0.change != .removed }.map(\.text).reduce(RichText.empty, +)
      let before = diff.pieces.filter { $0.change != .added }.map(\.text.plain).joined()
      let isAlternating = zip(diff.pieces, diff.pieces.dropFirst()).allSatisfy { $0.change != $1.change }
      #expect(after == new && before == old.plain && isAlternating)
      #expect(diff.isSame == (old == new))
    }
  }

  @Test func shouldKeepTheLongestCommonPart() throws {
    try forAll { (generator: inout SeededGenerator) in
      let old = (0..<Int.random(in: 0...25, using: &generator)).map { _ in Int.random(in: 0..<4, using: &generator) }
      let new = (0..<Int.random(in: 0...25, using: &generator)).map { _ in Int.random(in: 0..<4, using: &generator) }
      let runs = try #require(EditScript.runs(old, new, limit: 100))
      let common = runs.filter(\.isSame).reduce(0) { $0 + $1.old.count }
      let isTrue = runs.filter(\.isSame).allSatisfy { Array(old[$0.old]) == Array(new[$0.new]) }
      let (before, after) = (runs.flatMap { Array($0.old) }, runs.flatMap { Array($0.new) })
      let isAlternating = zip(runs, runs.dropFirst()).allSatisfy { $0.isSame != $1.isSame }
      #expect(common == Self.commonLength(old, new) && isTrue && isAlternating)
      #expect(before == Array(old.indices) && after == Array(new.indices))
    }
  }

  @Test func shouldStayBoundedOnTextsThatShareNothing() {
    let old = RichText((0..<40_000).map { "a\($0)" }.joined(separator: " "))
    let new = RichText((0..<40_000).map { "b\($0)" }.joined(separator: " "))
    #expect(TextDiff(from: old, to: new).pieces.map(\.change) == [.removed, .added])
  }

  @Test func shouldFindTheChangedSentencesOfAVeryDifferentText() {
    func sentence(_ index: Int, _ word: String) -> String { "Sentence \(index) says \(word) \(word)\(index) here. " }
    let old = (0..<1_000).map { sentence($0, "this") }
    let new = (0..<1_000).map { $0 % 2 == 0 ? old[$0] : sentence($0, "that") }
    let diff = TextDiff(from: RichText(old.joined()), to: RichText(new.joined()))
    #expect(diff.pieces.count { $0.change == .same } == 500)
    #expect(diff.pieces.filter { $0.change != .removed }.map(\.text.plain).joined() == new.joined())
    #expect(diff.pieces.filter { $0.change != .added }.map(\.text.plain).joined() == old.joined())
  }

  private static func commonLength(_ old: [Int], _ new: [Int]) -> Int {
    var lengths = [[Int]](repeating: [Int](repeating: 0, count: new.count + 1), count: old.count + 1)
    for (row, first) in old.enumerated() {
      for (column, second) in new.enumerated() {
        lengths[row + 1][column + 1] = first == second ? lengths[row][column] + 1 : max(lengths[row][column + 1], lengths[row + 1][column])
      }
    }
    return lengths[old.count][new.count]
  }
}
