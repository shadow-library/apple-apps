import FolioCore
import Observation
import SwiftUI

struct HistorySheet: View {
  let page: PageID

  var body: some View { EmptyView() }
}

struct ConflictsScreen: View {
  var body: some View { EmptyView() }
}

struct PageConflictsSheet: View {
  let page: PageID

  var body: some View { EmptyView() }
}

/// Shown at the top of a page while it has conflicts, and nothing otherwise.
struct ConflictBanner: View {
  let page: PageID

  var body: some View { EmptyView() }
}

@MainActor
@Observable
final class UpkeepRunner {
  init(workspace: FolioWorkspace) {}

  func start() {}
  func stop() {}
  func runIfDue() {}
}
