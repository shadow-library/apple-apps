import FolioCore
import Foundation
import Testing

@testable import Folio

@Suite("What a drag carries", TestTimeLimit.quick)
@MainActor
struct DragNameTests {
  @Test("should tell the pages of a drag apart from what was asked for later")
  func shouldNameThePage() {
    let (dragged, other) = (PageSummary(id: .new(), title: "Plan"), PageSummary(id: .new(), title: "Ideas"))
    let provider = PageDrag.begin(dragged)
    _ = PageDrag.begin(other)
    #expect(PageDrag.pages(named: DragName.names(in: [provider])) == [dragged.id])
    #expect(PageDrag.pages(named: DragName.names(in: [NSItemProvider(object: "Plan" as NSString)])).isEmpty)
  }

  @Test("should go by the rows that are dragged when the list asked another row later")
  func shouldSettleOnTheRowsDragged() {
    let drag = LayoutDrag()
    let (database, dragged, other) = (PageID.new(), PageID.new(), PageID.new())
    let provider = drag.begin(.rows([dragged], from: .flag(true)), of: database, names: ["One"])
    let number = drag.number
    _ = drag.begin(.rows([other], from: nil), of: database, names: ["Two"])
    #expect(drag.rows(in: database)?.rows == [other])
    #expect(drag.settle(on: DragName.names(in: [provider])))
    #expect(drag.rows(in: database)?.rows == [dragged])
    #expect(drag.rows(in: database)?.source == .flag(true))
    #expect(drag.number == number)
    drag.end()
    #expect(!drag.settle(on: DragName.names(in: [provider])))
    #expect(drag.rows(in: database) == nil)
  }
}
