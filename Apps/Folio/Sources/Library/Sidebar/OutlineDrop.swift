import CoreGraphics
import FolioCore
import SwiftUI

/// Where dragged pages would land, and how the line under the pointer shows it.
nonisolated struct OutlineDrop: Equatable {
  enum Mark: Equatable {
    case above(depth: Int)
    case below(depth: Int)
    case inside
  }

  let line: PageID
  let mark: Mark
  let container: PageContainer
  let position: PagePosition

  /// The outer quarters of a line put a page beside it and the middle puts it inside. Under the last page of a branch, the pointer's depth says which of the branches
  /// that end there the page goes after.
  static func plan(_ moved: [PageID], onto index: Int, height fraction: CGFloat, depth: Int, lines: [SidebarTree.Line], tree: SidebarTree) -> OutlineDrop? {
    guard lines.indices.contains(index), !moved.isEmpty else { return nil }
    let line = lines[index]
    if takesInside(line, moved, tree), (0.25...0.75).contains(fraction) {
      let container: PageContainer = line.page.variant.known == .database ? .database(line.id) : .page(line.id)
      return OutlineDrop(line: line.id, mark: .inside, container: container, position: .last)
    }
    let drop = fraction < 0.5 ? above(line, tree) : below(line, depth: depth, next: lines.indices.contains(index + 1) ? lines[index + 1].depth : 0, tree)
    // Beside itself, a page would stay where it is.
    guard drop.position != .before(line.id) || !moved.contains(line.id), !moved.contains(where: { drop.position == .after($0) }) else { return nil }
    return tree.accepts(moved, into: drop.container.parent) ? drop : nil
  }

  private static func takesInside(_ line: SidebarTree.Line, _ moved: [PageID], _ tree: SidebarTree) -> Bool {
    line.page.variant.known != nil && tree.accepts(moved, into: line.id)
  }

  private static func above(_ line: SidebarTree.Line, _ tree: SidebarTree) -> OutlineDrop {
    OutlineDrop(line: line.id, mark: .above(depth: line.depth), container: home(of: line.id, tree), position: .before(line.id))
  }

  private static func below(_ line: SidebarTree.Line, depth: Int, next: Int, _ tree: SidebarTree) -> OutlineDrop {
    if line.isOpen { return OutlineDrop(line: line.id, mark: .below(depth: line.depth + 1), container: .page(line.id), position: .first) }
    let path = tree.ancestors(of: line.id) + [line.id]
    let chosen = min(max(depth, min(next, line.depth)), path.count - 1)
    let sibling = path[max(chosen, 0)]
    return OutlineDrop(line: line.id, mark: .below(depth: max(chosen, 0)), container: home(of: sibling, tree), position: .after(sibling))
  }

  private static func home(of page: PageID, _ tree: SidebarTree) -> PageContainer { tree.ancestors(of: page).last.map(PageContainer.page) ?? .workspace }
}
