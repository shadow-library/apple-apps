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
      case .novel(let novel): NovelPageView(novel: novel, context: context, hooks: hooks).id(novel)
      case .storage: StorageView(context: context.storage)
      }
    }
  }
}
