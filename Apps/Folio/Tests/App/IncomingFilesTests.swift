import Foundation
import Testing

@testable import Folio

@Suite("Files the system opens", TestTimeLimit.quick)
struct IncomingFilesTests {
  private let first = URL(filePath: "/tmp/First.foliopages")
  private let second = URL(filePath: "/tmp/Second.foliopages")

  @Test func shouldGiveFilesToTheWindowThatGotThem() {
    let incoming = IncomingFiles()
    let (here, there) = (WindowMark(), WindowMark())
    incoming.receive(first, in: here)
    incoming.receive(second, in: here)
    #expect(incoming.take(in: there).isEmpty)
    #expect(incoming.take(in: here) == [first, second])
    #expect(incoming.take(in: here).isEmpty)
  }

  @Test func shouldGiveAFileOfAClosedWindowToAnother() {
    let incoming = IncomingFiles()
    var closed: WindowMark? = WindowMark()
    if let closed { incoming.receive(first, in: closed) }
    closed = nil
    #expect(incoming.arrivals == 2, "beside it another window may be in front all the time, and nothing else would make that one look")
    #expect(incoming.take(in: WindowMark()) == [first])
  }

  @Test func shouldNotWakeTheWindowsForOneThatClosedWithNothingLeft() {
    let incoming = IncomingFiles()
    var closed: WindowMark? = WindowMark()
    if let closed {
      incoming.receive(first, in: closed)
      #expect(incoming.take(in: closed) == [first])
    }
    closed = nil
    #expect(incoming.arrivals == 1)
  }

  @Test func shouldFollowAFileThatIsOpenedAgainElsewhere() {
    let incoming = IncomingFiles()
    let (here, there) = (WindowMark(), WindowMark())
    incoming.receive(first, in: here)
    incoming.receive(first, in: there)
    #expect(incoming.arrivals == 2)
    #expect(incoming.take(in: here).isEmpty && incoming.take(in: there) == [first])
  }

  @Test func shouldKeepDroppedFilesWhileAnotherSheetIsOpen() {
    let window = FolioWindowModel()
    window.navigator.sheet = .export(.workspace)
    window.importFiles([first])
    window.navigator.isSheetBusy = true
    window.importFiles([second])
    #expect(window.navigator.sheet == .export(.workspace))
    window.navigator.sheet = nil
    window.importFiles([])
    #expect(window.navigator.sheet == .importFiles([first, second]))
    window.navigator.sheet = nil
    window.importFiles([])
    #expect(window.navigator.sheet == nil)
  }
}
