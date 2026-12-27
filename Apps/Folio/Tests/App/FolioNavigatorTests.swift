import FolioCore
import Foundation
import ShadowAppShell
import ShadowCore
import Testing

@testable import Folio

@MainActor
@Suite("FolioNavigator", TestTimeLimit.quick)
struct FolioNavigatorTests {
  private let first = PageID(UUID.v7())
  private let second = PageID(UUID.v7())
  private let block = BlockID(UUID.v7())

  @Test("should replace what is on screen when a place is opened, and add to it when a link is followed")
  func shouldOpenAndPushInColumns() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.open(.page(first))
    navigator.push(.page(second))
    #expect(navigator.root == .page(first))
    #expect(navigator.path == [.page(second)])
    navigator.open(.trash)
    #expect(navigator.root == .trash)
    #expect(navigator.path.isEmpty)
  }

  @Test("should keep each tab's stack, and clear it when the tab is chosen again")
  func shouldKeepTabStacks() {
    let navigator = FolioNavigator(layout: .tabs)
    navigator.push(.page(first))
    navigator.choose(tab: .search)
    navigator.push(.page(second))
    #expect(navigator.place == .page(second))
    navigator.choose(tab: .workspace)
    #expect(navigator.place == .page(first))
    navigator.choose(tab: .workspace)
    #expect(navigator.place == .home)
    #expect(navigator.paths[.search] == [.page(second)])
  }

  @Test("should show the same page after the window changes between columns and tabs")
  func shouldCarryThePlaceOver() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.open(.page(first))
    navigator.push(.page(second))
    navigator.layout = .tabs
    #expect(navigator.place == .page(second))
    navigator.layout = .columns
    navigator.consumePending(for: navigator.root)
    #expect(navigator.place == .page(second))
  }

  @Test("should go on with a page made anew wherever the old one was open", arguments: [FolioLayout.columns, .tabs])
  func shouldReplaceAPage(_ layout: FolioLayout) {
    let navigator = FolioNavigator(layout: layout)
    let new = PageID(UUID.v7())
    navigator.open(.page(first))
    navigator.push(.page(second))
    navigator.replace(first, with: new)
    navigator.consumePending(for: navigator.root)
    #expect(navigator.place == .page(second))
    navigator.goBack()
    #expect(navigator.place == .page(new))
    navigator.replace(new, with: first)
    navigator.goForward()
    #expect(navigator.place == .page(second) && navigator.canGoBack)
  }

  @Test("should go back and forward through what was shown")
  func shouldGoBackAndForward() {
    let navigator = FolioNavigator(layout: .columns)
    #expect(!navigator.canGoBack)
    navigator.open(.page(first))
    navigator.open(.page(second))
    navigator.goBack()
    #expect(navigator.place == .page(first))
    #expect(navigator.canGoForward)
    navigator.goForward()
    #expect(navigator.place == .page(second))
    navigator.goBack()
    navigator.open(.search)
    #expect(!navigator.canGoForward)
  }

  @Test("should have a root that took the place of a stack with a page on it started, where the system leaves it")
  func shouldStartARootThatWasLeft() async throws {
    let navigator = FolioNavigator(layout: .columns, roots: DetailRoots(settleTime: .milliseconds(5)))
    navigator.open(.page(first))
    navigator.open(.search)
    try await Task.sleep(for: .milliseconds(60))
    #expect(navigator.roots.stack == 0, "a stack without a page on it leaves no root behind")
    navigator.push(.page(second))
    navigator.open(.trash)
    for _ in 0..<200 where navigator.roots.stack == 0 { try await Task.sleep(for: .milliseconds(10)) }
    #expect(navigator.roots.stack > 0)
  }

  @Test("should bring back the pages of a place that has not shown yet")
  func shouldKeepPendingPages() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.open(.search)
    navigator.push(.page(first))
    navigator.push(.page(second))
    navigator.open(.trash)
    navigator.goBack()
    navigator.forget(first)
    #expect(navigator.root == .search && navigator.path.isEmpty)
    navigator.goForward()
    navigator.goBack()
    navigator.consumePending(for: .trash)
    navigator.consumePending(for: .search)
    #expect(navigator.path == [.page(second)])
  }

  @Test("should not lead forward to a page that has gone")
  func shouldForgetAPageThatWasLeft() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.open(.page(first))
    navigator.open(.page(second))
    navigator.goBack()
    navigator.forget(second)
    #expect(navigator.place == .page(first) && !navigator.canGoForward)
  }

  @Test("should leave a page that has gone everywhere it was open")
  func shouldForgetAPage() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.open(.page(first))
    navigator.push(.page(second))
    navigator.forget(first)
    #expect(navigator.root == .page(second))
    #expect(navigator.path.isEmpty)
    navigator.forget(second)
    #expect(navigator.root == .home)
  }

  @Test("should hand the block to scroll to over once, and only to its own page")
  func shouldHandOverTheFocusOnce() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.push(.page(first), focus: block)
    #expect(navigator.takeFocus(on: second) == nil)
    #expect(navigator.takeFocus(on: first) == block)
    #expect(navigator.takeFocus(on: first) == nil)
  }

  @Test("should keep a sheet that has something to lose until it goes by itself")
  func shouldKeepABusySheet() {
    let navigator = FolioNavigator(layout: .columns)
    navigator.sheet = .importFiles([])
    navigator.sheet = .rename(first)
    #expect(navigator.sheet == .rename(first))
    navigator.isSheetBusy = true
    navigator.sheet = .importFiles([])
    #expect(navigator.sheet == .rename(first))
    navigator.sheet = nil
    #expect(navigator.sheet == nil)
    navigator.sheet = .importFiles([])
    #expect(navigator.sheet == .importFiles([]))
  }
}
