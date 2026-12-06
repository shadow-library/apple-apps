import ReaderCore
import SwiftUI

enum LibraryRoute: Hashable {
  case novel(NovelID)
  case storage
}

extension View {
  func libraryDestinations(context: LibraryContext, hooks: LibraryHooks) -> some View {
    navigationDestination(for: LibraryRoute.self) { route in
      switch route {
      case .novel(let novel): NovelPageView(novel: novel, context: context, hooks: hooks)
      case .storage: StorageView(context: context.storage)
      }
    }
  }
}

struct LibraryTab: View {
  let context: LibraryContext
  let hooks: LibraryHooks
  @State private var path: [LibraryRoute] = []

  var body: some View {
    NavigationStack(path: $path) {
      LibraryView(context: context, hooks: hooks) { path.append($0) }
        .libraryDestinations(context: context, hooks: hooks)
    }
  }
}
