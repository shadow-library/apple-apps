import Foundation
import ShadowTestSupport
import Testing

@testable import NovelForge

@MainActor
@Suite("Section navigation", TestTimeLimit.standard)
struct SectionNavigationTests {
  @Test func shouldAlwaysHaveANavigatorAndKeepTheLastOneOnceNothingIsSelected() {
    let navigators = NovelNavigators()
    let novel = UUID()

    _ = navigators.current(for: nil)
    let shown = navigators.current(for: novel)

    #expect(shown === navigators.navigator(for: novel))
    #expect(navigators.current(for: nil) === shown, "a sheet still leaving keeps its navigator")
  }

  @Test func shouldRebuildASectionWhoseRootNeverStarted() async throws {
    let roots = SectionRoots(settleTime: .milliseconds(5))

    roots.watch(.chat) { true }

    try await wait { roots.stacks[.chat, default: 0] > 0 }
  }

  @Test func shouldLeaveARunningSectionAlone() async throws {
    let roots = SectionRoots(settleTime: .milliseconds(5))
    let running = Task { await roots.run(.chat) }
    defer { running.cancel() }
    try await wait { roots.isRunning(.chat) }

    roots.watch(.chat) { true }
    try await Task.sleep(for: .milliseconds(60))

    #expect(roots.stacks[.chat] == nil)
  }

  @Test func shouldPopNothingFromASectionAtItsRoot() {
    for layout in [NovelLayout.regular, .compact] {
      let navigator = NovelNavigator(novel: UUID(), layout: layout)
      navigator.show(.story)
      navigator.pop(.story)
      #expect(navigator.isAtRoot(.story) && navigator.section == .story)
    }
  }

  private func wait(until condition: () -> Bool) async throws {
    for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(condition())
  }
}
