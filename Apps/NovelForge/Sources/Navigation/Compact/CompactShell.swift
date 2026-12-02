import SwiftUI

struct CompactShell: View {
  let library: LibraryModel
  let navigators: NovelNavigators
  let readers: NovelReaders
  @State private var shown: NovelNavigator?

  var body: some View {
    @Bindable var library = library
    NavigationStack(path: CompactPath.binding(selection: $library.selection, navigators: navigators)) {
      LibrarySidebar(library: library, layout: .compact)
        .navigationDestination(for: CompactNovel.self) { root in
          CompactNovelView(navigator: navigators.navigator(for: root.novel), readers: readers, context: library.context(for: root.novel))
            .id(root.novel)
        }
    }
    .environment(shown)
    .onChange(of: library.selection, initial: true) { _, selection in
      if let selection { shown = navigators.navigator(for: selection) }
    }
  }
}
