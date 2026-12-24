import CoreGraphics
import FolioCore
import Testing

@testable import Folio

@Suite("Block measures", TestTimeLimit.quick)
struct BlockMeasureTests {
  @Test func shouldCenterReadableWordsInAWideWindow() {
    let column = BlockColumn(isCompact: false, isFullWidth: false)
    let span = column.span(in: 1400)
    #expect(span.upperBound - span.lowerBound == BlockColumn.readableWidth)
    #expect(span.lowerBound - column.margin == 1400 - column.trailing - span.upperBound)
    #expect(column.gutter <= column.margin)
  }

  @Test func shouldUseTheWholeWidthWhenAsked() {
    let column = BlockColumn(isCompact: false, isFullWidth: true)
    #expect(column.span(in: 1400) == column.margin...(1400 - column.trailing))
  }

  @Test func shouldKeepWordsReadableOnTheNarrowestPhone() {
    let column = BlockColumn(isCompact: true, isFullWidth: false)
    let span = column.span(in: 320)
    #expect(span.upperBound - span.lowerBound >= 260)
    #expect(column.gutter <= column.margin)
  }

  @Test func shouldShareWhatTheOwnerLeftBetweenOpenColumns() {
    let columns = [TableColumn(id: "a", width: 200), TableColumn(id: "b"), TableColumn(id: "c")]
    #expect(TableWidths.widths(of: columns, in: 720) == [200, 260, 260])
    #expect(TableWidths.widths(of: columns, in: 300) == [200, TableWidths.comfortable, TableWidths.comfortable])
    #expect(TableWidths.widths(of: [TableColumn(id: "a", width: 4)], in: 300) == [TableWidths.narrowest])
  }

  @Test func shouldFindTheColumnUnderAPoint() {
    let widths: [CGFloat] = [100, 200]
    #expect(TableWidths.edges(widths) == [0, 100, 300])
    #expect(TableWidths.column(at: 99, widths) == 0)
    #expect(TableWidths.column(at: 100, widths) == 1)
    #expect(TableWidths.column(at: 300, widths) == nil)
    #expect(TableWidths.column(at: -1, widths) == nil)
  }

  @Test func shouldKeepAColumnWideEnoughToHold() {
    #expect(TableWidths.resized(100, by: -90) == Int(TableWidths.narrowest))
    #expect(TableWidths.resized(100, by: 20.4) == 120)
  }

  @Test func shouldNotBlowUpASmallPicture() {
    let small = BlockFiles.picture(width: 300, height: 150)
    #expect(ImageMeasure.size(of: small, permille: nil, in: 720) == CGSize(width: 300, height: 150))
    #expect(ImageMeasure.size(of: small, permille: 1000, in: 720) == CGSize(width: 720, height: 360))
  }

  @Test func shouldFitALargePictureIntoThePage() {
    #expect(ImageMeasure.size(of: BlockFiles.picture(width: 4000, height: 2000), permille: nil, in: 700) == CGSize(width: 700, height: 350))
    #expect(ImageMeasure.size(of: BlockFiles.picture(width: nil, height: nil), permille: 500, in: 600) == CGSize(width: 300, height: 200))
  }

  @Test func shouldTakeTheDragOfACenteredPictureTwice() {
    #expect(ImageMeasure.permille(afterDragging: 300, by: 60, in: 600) == 600)
    #expect(ImageMeasure.permille(afterDragging: 300, by: 60, sides: 2, in: 600) == 700)
    #expect(ImageMeasure.permille(afterDragging: 300, by: -900, in: 600) == 100)
    #expect(ImageMeasure.permille(afterDragging: 300, by: 900, in: 600) == 1000)
  }

  @Test func shouldScrollFasterTheNearerADragIsToTheEdge() {
    #expect(DragScrolling.step(at: 300, height: 600) == 0)
    #expect(DragScrolling.step(at: 28, height: 600) == -DragScrolling.fastest / 2)
    #expect(DragScrolling.step(at: 0, height: 600) == -DragScrolling.fastest)
    #expect(DragScrolling.step(at: 640, height: 600) == DragScrolling.fastest)
    #expect(DragScrolling.step(at: 10, height: 80) == 0)
  }
}

@Suite("Code lines", TestTimeLimit.quick)
struct CodeLinesTests {
  @Test func shouldFindTheWidestLine() {
    #expect(CodeLines.longest(of: "let a = 1\nlet longer = 2\n\nend") == "let longer = 2")
    #expect(CodeLines.longest(of: "\t\t\tx\n1234567890") == "            x")
    #expect(CodeLines.longest(of: "漢字漢字\nabcdef") == "漢字漢字")
    #expect(CodeLines.longest(of: "") == "")
  }
}
