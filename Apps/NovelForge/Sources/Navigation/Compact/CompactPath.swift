import SwiftUI

@MainActor
enum CompactPath {
  /// The library's stack holds the selected novel's path, its own stop first; Back past that stop leaves the novel.
  static func binding(selection: Binding<UUID?>, navigators: NovelNavigators) -> Binding<NavigationPath> {
    Binding(
      get: { selection.wrappedValue.map { navigators.navigator(for: $0).compactPath } ?? NavigationPath() },
      set: { path in
        guard let novel = selection.wrappedValue else { return }
        navigators.navigator(for: novel).compactBinding.wrappedValue = path
        if path.isEmpty { selection.wrappedValue = nil }
      })
  }
}
