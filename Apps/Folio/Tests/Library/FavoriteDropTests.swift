import FolioCore
import Testing

@testable import Folio

@Suite("Library favorite drops", TestTimeLimit.quick)
@MainActor
struct FavoriteDropTests {
  private let pages = (0..<4).map { _ in PageID.new() }

  @Test("should leave a favorite where it is when it is dropped at its own place")
  func shouldStayAtOwnPlace() {
    #expect(WorkspaceList.position(at: 1, among: pages, of: [pages[1]]) == .before(pages[2]))
    #expect(WorkspaceList.position(at: 2, among: pages, of: [pages[1]]) == .before(pages[2]))
    #expect(WorkspaceList.position(at: 3, among: pages, of: [pages[3]]) == .last)
  }

  @Test("should put what is dropped before the first page that is not dragged along")
  func shouldSkipDraggedPages() {
    #expect(WorkspaceList.position(at: 0, among: pages, of: [pages[2]]) == .before(pages[0]))
    #expect(WorkspaceList.position(at: 1, among: pages, of: [pages[1], pages[2]]) == .before(pages[3]))
    #expect(WorkspaceList.position(at: 4, among: pages, of: [pages[0]]) == .last)
  }
}
