import FolioCore
import Foundation

/// The pages of a folder in the owner's order, and what moving some of them asks of the store.
nonisolated struct FolderOrder: Equatable {
  struct Move: Equatable {
    let pages: [PageID]
    let position: PagePosition
  }

  private(set) var pages: [PageID]

  init(_ pages: [PageID]) {
    self.pages = pages
  }

  /// `destination` counts the places before the move, as a list gives it. Nil when nothing moves.
  mutating func move(_ indices: IndexSet, to destination: Int) -> Move? {
    let moved = indices.filter(pages.indices.contains).map { pages[$0] }
    guard !moved.isEmpty else { return nil }
    let next = pages.indices.first { $0 >= destination && !indices.contains($0) }.map { pages[$0] }
    let old = pages
    pages.removeAll(where: Set(moved).contains)
    pages.insert(contentsOf: moved, at: next.flatMap { pages.firstIndex(of: $0) } ?? pages.endIndex)
    return pages == old ? nil : Move(pages: moved, position: next.map { .before($0) } ?? .last)
  }

  func canStep(_ page: PageID, by step: Int) -> Bool { pages.firstIndex(of: page).map { pages.indices.contains($0 + step) } ?? false }

  /// One place up or down, for the menu and the keyboard.
  mutating func step(_ page: PageID, by step: Int) -> Move? {
    guard canStep(page, by: step), let index = pages.firstIndex(of: page) else { return nil }
    return move(IndexSet(integer: index), to: step < 0 ? index + step : index + step + 1)
  }
}
