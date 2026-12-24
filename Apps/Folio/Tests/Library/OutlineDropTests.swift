import CoreGraphics
import FolioCore
import Testing

@testable import Folio

@Suite("Library outline drops", TestTimeLimit.quick)
@MainActor
struct OutlineDropTests {
  private func plan(
    _ moved: [PageID], onto page: PageID, height: CGFloat, depth: Int = 0, open: (LibraryBench) -> Set<PageID> = { [$0.work, $0.plan] }, in bench: LibraryBench
  ) async throws -> OutlineDrop? {
    let tree = try await bench.tree()
    let lines = tree.lines(open: open(bench))
    let index = try #require(lines.firstIndex { $0.id == page })
    return OutlineDrop.plan(moved, onto: index, height: height, depth: depth, lines: lines, tree: tree)
  }

  @Test("should put a page inside the one it is dropped on the middle of")
  func shouldPutInside() async throws {
    let bench = try await LibraryBench()
    let page = try await plan([bench.home], onto: bench.plan, height: 0.5, in: bench)
    #expect(page == OutlineDrop(line: bench.plan, mark: .inside, container: .page(bench.plan), position: .last))
    let row = try await plan([bench.home], onto: bench.clients, height: 0.5, in: bench)
    #expect(row?.container == .database(bench.clients))
  }

  @Test("should put a page before a line at its upper edge")
  func shouldPutAbove() async throws {
    let bench = try await LibraryBench()
    let drop = try await plan([bench.home], onto: bench.ideas, height: 0.1, in: bench)
    #expect(drop == OutlineDrop(line: bench.ideas, mark: .above(depth: 2), container: .page(bench.plan), position: .before(bench.ideas)))
  }

  @Test("should put a page first in an open branch at its lower edge")
  func shouldPutFirstInOpenBranch() async throws {
    let bench = try await LibraryBench()
    let drop = try await plan([bench.home], onto: bench.plan, height: 0.9, in: bench)
    #expect(drop == OutlineDrop(line: bench.plan, mark: .below(depth: 2), container: .page(bench.plan), position: .first))
  }

  @Test("should let the pointer choose which of the branches that end at a line the page goes after")
  func shouldChooseBranchByDepth() async throws {
    let bench = try await LibraryBench()
    // Clients is the last page of Work, and Home at the top follows it.
    let inside = try await plan([bench.home], onto: bench.clients, height: 0.9, depth: 5, in: bench)
    #expect(inside?.position == .after(bench.clients))
    #expect(inside?.container == .page(bench.work))
    let outside = try await plan([bench.notes], onto: bench.clients, height: 0.9, depth: 0, in: bench)
    #expect(outside == OutlineDrop(line: bench.clients, mark: .below(depth: 0), container: .workspace, position: .after(bench.work)))
    // Under Ideas comes Clients, one level out: the page cannot leave Work there.
    let middle = try await plan([bench.home], onto: bench.ideas, height: 0.9, depth: 0, in: bench)
    #expect(middle?.position == .after(bench.plan))
  }

  @Test("should refuse what a move refuses, and what would change nothing")
  func shouldRefuse() async throws {
    let bench = try await LibraryBench()
    #expect(try await plan([bench.plan], onto: bench.notes, height: 0.5, in: bench) == nil, "a page into its own branch")
    #expect(try await plan([bench.plan], onto: bench.notes, height: 0.1, in: bench) == nil, "a page beside its own subpage")
    #expect(try await plan([bench.home], onto: bench.home, height: 0.1, in: bench) == nil, "a page before itself")
    #expect(try await plan([bench.home], onto: bench.home, height: 0.9, in: bench) == nil, "a page after itself")
    #expect(try await plan([bench.archive], onto: bench.notes, height: 0.1, in: bench) == nil, "a folder into a page")
    #expect(try await plan([], onto: bench.home, height: 0.5, in: bench) == nil, "nothing")
  }

  @Test("should use the whole line beside a page that takes nothing inside")
  func shouldSplitLineInHalves() async throws {
    let bench = try await LibraryBench()
    let above = try await plan([bench.archive], onto: bench.home, height: 0.4, in: bench)
    #expect(above?.position == .before(bench.home))
    let below = try await plan([bench.archive], onto: bench.home, height: 0.6, in: bench)
    #expect(below?.position == .after(bench.home))
  }
}
