import ShadowReading
import Testing

@testable import ReaderCore

@Suite("Title layout", TestTimeLimit.quick)
struct TitleLayoutTests {
  private func fit(_ title: String, lines: Int = 4, width: Int = 12) -> TitleLayout {
    TitleLayout.fit(title, maxLinesPerLayout: lines, maxCharactersPerLine: width)
  }

  @Test func shouldKeepAShortTitleOnOneLineAtFullScale() {
    #expect(fit("Dune") == TitleLayout(lines: ["Dune"], scale: 1.0, isTruncated: false))
  }

  @Test func shouldWrapOnWordBoundaries() {
    #expect(fit("The Long Voyage Home") == TitleLayout(lines: ["The Long", "Voyage Home"], scale: 1.0, isTruncated: false))
  }

  @Test func shouldShrinkBeforeTruncating() {
    let layout = fit("Alpha Beta Gamma Delta Epsilon Zeta", lines: 3, width: 10)
    #expect(layout.scale < 1.0)
    #expect(!layout.isTruncated)
    #expect(layout.lines.count <= 3)
    #expect(layout.lines.joined(separator: " ") == "Alpha Beta Gamma Delta Epsilon Zeta")
  }

  @Test func shouldUseTheScaleStepsInOrder() {
    #expect(fit("aaaa bbbb cccc", lines: 1, width: 10).scale == 0.64)
    #expect(fit("aaaa bbbb", lines: 1, width: 8).scale == 0.86)
    #expect(fit("aaaa bbbb", lines: 1, width: 9).scale == 1.0)
    #expect(fit("aaaa bbbb cccc ddd", lines: 1, width: 14).scale == 0.74)
    #expect(TitleLayout.scaleSteps == [1.0, 0.86, 0.74, 0.64])
  }

  @Test func shouldTruncateWithAnEllipsisWhenNothingFits() {
    let layout = fit(String(repeating: "word ", count: 40), lines: 2, width: 10)
    #expect(layout.isTruncated)
    #expect(layout.scale == 0.64)
    #expect(layout.lines.count == 2)
    #expect(layout.lines[1].hasSuffix("…"))
    #expect(layout.lines.allSatisfy { $0.count <= Int((10 / 0.64).rounded(.down)) })
  }

  @Test func shouldSplitAWordLongerThanALineAtTheLastScale() {
    let layout = fit(String(repeating: "x", count: 30), lines: 4, width: 12)
    #expect(layout.scale == 0.64)
    #expect(layout.lines.joined() == String(repeating: "x", count: 30))
    #expect(!layout.isTruncated)
  }

  @Test func shouldReturnNoLinesForAnEmptyOrBlankTitle() {
    #expect(fit("").lines.isEmpty)
    #expect(fit("   \n\t ").lines.isEmpty)
    #expect(!fit("").isTruncated)
  }

  @Test func shouldCollapseWhitespaceInTheTitle() {
    #expect(fit("  A   B\n C ").lines == ["A B C"])
  }

  @Test func shouldBreakCJKPerCharacterByCount() {
    let layout = fit("三体之黑暗森林", lines: 4, width: 8)
    #expect(layout.lines == ["三体之黑", "暗森林"])
    #expect(!layout.isVertical)
    #expect(!layout.isTruncated)
  }

  @Test func shouldTruncateALongCJKTitle() {
    let layout = fit(String(repeating: "长", count: 100), lines: 2, width: 12)
    #expect(layout.isTruncated)
    #expect(layout.lines.count == 2)
    #expect(layout.lines[1].hasSuffix("…"))
  }

  @Test func shouldMixLatinWordsAndCJKCharacters() {
    #expect(fit("Re:零 开始", lines: 4, width: 12).lines == ["Re:零 开始"])
  }

  @Test func shouldCapTheLineCountAtFourAndTolerateDegenerateInputs() {
    #expect(fit(String(repeating: "word ", count: 80), lines: 99, width: 10).lines.count <= 4)
    #expect(fit("abc", lines: 0, width: 0) == TitleLayout(lines: ["…"], scale: 0.64, isTruncated: true))
    #expect(fit("abc", lines: -3, width: -3) == TitleLayout(lines: ["…"], scale: 0.64, isTruncated: true))
  }

  @Test func shouldCountHalfwidthKatakanaAsOneColumnAndFullwidthFormsAsTwo() {
    #expect(CJK.columns("ｱ") == 1)
    #expect(CJK.columns("ﾝ") == 1)
    #expect(CJK.columns("ア") == 2)
    #expect(CJK.columns("Ａ") == 2)
    #expect(CJK.columns("！") == 2)
    #expect(CJK.columns("￥") == 2)
    #expect(fit("ｱｲｳｴ", lines: 4, width: 4).lines == ["ｱｲｳｴ"])
  }

  @Test func shouldCountWideCharactersAsTwoColumns() {
    #expect(fit("一二三四五六", lines: 4, width: 6).lines == ["一二三", "四五六"])
    #expect(fit("ab一二", lines: 4, width: 6).lines == ["ab一二"])
  }

  @Test func shouldNeverStartALineWithClosingPunctuation() {
    let layout = fit("一二三四。五六", lines: 4, width: 8)
    #expect(layout.lines == ["一二三四。", "五六"])
    #expect(layout.lines.allSatisfy { !($0.first.map(CJK.noLineStart.contains) ?? false) })
    #expect(fit("一二三四五六七八」九", lines: 4, width: 8).lines.allSatisfy { !$0.hasPrefix("」") })
  }

  @Test func shouldKeepCombiningMarksAndSurrogatePairsWholeWhenSplitting() {
    let accented = String(repeating: "e\u{301}", count: 40)
    let layout = fit(accented, lines: 4, width: 10)
    #expect(layout.lines.joined() == accented)
    #expect(layout.lines.allSatisfy { $0.count <= 15 })
    let astral = String(repeating: "𠮷", count: 10)
    #expect(fit(astral, lines: 4, width: 8).lines.joined() == astral)
  }

  @Test func shouldKeepEmojiZWJSequencesWhole() {
    let family = "👨‍👩‍👧‍👦"
    let layout = fit(String(repeating: family, count: 12), lines: 4, width: 8)
    #expect(layout.lines.allSatisfy { line in line.allSatisfy { $0 == Character(family) } })
    #expect(layout.lines.joined().count <= 12)
  }

  @Test func shouldFitAMegabyteTitleQuickly() {
    let long = fit(String(repeating: "word ", count: 250_000), lines: 3, width: 12)
    #expect(long.isTruncated && long.lines.count == 3)
    let cjk = fit(String(repeating: "长", count: 400_000), lines: 2, width: 10)
    #expect(cjk.isTruncated && cjk.lines.count == 2)
    let word = fit(String(repeating: "x", count: 1_000_000), lines: 2, width: 10)
    #expect(word.isTruncated && word.lines.count == 2)
  }

  @Test func shouldNeverExceedTheWidthAtTheChosenScale() {
    for title in ["A", "A B C D E F G H I J K L M N", "Supercalifragilisticexpialidocious Title", "日本語のタイトルがとても長い場合の例です"] {
      let layout = fit(title, lines: 3, width: 8)
      let width = Int((8 / layout.scale).rounded(.down))
      #expect(layout.lines.allSatisfy { CJK.columns($0) <= width }, "\(title)")
      #expect(layout.lines.count <= 3)
    }
  }
}
