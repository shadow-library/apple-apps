import FolioCore
import Observation
import SwiftUI

/// The beginnings of the pages whose cards are on screen, for views that show content. Only those are read, and read again when one of their blocks changes.
@MainActor
@Observable
final class CardPreviews {
  /// What each loaded row has to show; a row that has nothing is in `loaded` alone.
  private(set) var previews: RowPreviews?
  private(set) var wanted: Set<PageID> = []
  @ObservationIgnored private var shown: Set<PageID> = []
  @ObservationIgnored private var settling: Task<Void, Never>?

  func appeared(_ row: PageID) {
    guard shown.insert(row).inserted, !wanted.contains(row) else { return }
    settle()
  }

  func disappeared(_ row: PageID) { shown.remove(row) }

  /// Scrolling brings cards one by one; they are asked for together.
  private func settle() {
    guard settling == nil else { return }
    settling = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(60))
      guard let self, !Task.isCancelled else { return }
      settling = nil
      // What was read stays while there is little of it, so that scrolling back shows it at once.
      wanted = wanted.count > Self.kept ? shown : wanted.union(shown)
    }
  }

  func observe(_ workspace: FolioWorkspace) async {
    let rows = Array(wanted)
    guard !rows.isEmpty else { return }
    do {
      for try await loaded in workspace.observe(RowPreviews.kinds, { try RowPreviews.load(rows, in: $0) }) { previews = loaded }
    } catch {
      // A card without its picture still says what it is; the next card on screen asks again.
      return
    }
  }

  private static let kept = 240
}
